import Foundation

// 이 파일은 Firebase SDK(FirebaseFirestore)가 프로젝트에 추가되면 자동으로 컴파일된다.
// SDK가 없는 동안에는 #if canImport 가드로 전체가 비활성화되어 빌드에 영향이 없다.
// (SDK 추가 후 첫 컴파일에서 API 시그니처를 한 번 점검/조정할 수 있음)

#if canImport(FirebaseFirestore)
import FirebaseFirestore

// 공유 보드(지뢰 대결)는 지연이 중요해 Realtime Database로 동기화한다(있을 때).
// SDK가 없으면 자동으로 Firestore 폴백(아래 #else 경로)이 쓰인다.
#if canImport(FirebaseDatabase)
import FirebaseDatabase
#endif

// 익명 인증: 보안 규칙(auth != null)을 만족시키기 위해 매칭 전에 로그인 상태를 보장한다.
#if canImport(FirebaseAuth)
import FirebaseAuth
#endif

/// Firestore 기반 실시간 매치메이킹 + 레이스 동기화.
/// `matches` 컬렉션의 대기열에서 같은 난이도 상대를 찾아 매칭하고,
/// 매치 문서의 players 맵으로 진행률/결과를 주고받는다.
@MainActor
final class FirebaseMatchService: MatchService {
    var onOpponent: ((OpponentStatus) -> Void)?
    var onRoomCode: ((String) -> Void)?
    var onRemoteBoard: ((SharedBoardState) -> Void)?
    var onOpponentLeft: (() -> Void)?
    var onPing: ((Int) -> Void)?
    var onFlagPenalty: (() -> Void)?

    // 콘솔에서 만든 데이터베이스 ID가 "(default)"가 아니라 "mineappdatabase"이므로 명시한다.
    private let db = Firestore.firestore(database: "mineappdatabase")
    private let myId = UUID().uuidString
    // 환경설정에서 정한 사용자 닉네임을 상대에게 보여준다(랜덤 이름이 아니라).
    private let myName = RankingStore.shared.nickname
    private var matchRef: DocumentReference?
    private var opponentId: String?
    // 상대가 끝났는지(이김/짐/나감) 추적. leave() 때 "내가 마지막"인지 판단해 문서를 삭제할지 결정한다.
    private var opponentDone = false
    private var listener: ListenerRegistration?

    #if canImport(FirebaseDatabase)
    // 공유 보드 전용 RTDB 노드: boards/<matchId>
    private var boardRef: DatabaseReference?
    private var boardHandle: DatabaseHandle?
    // 협동 이벤트(확성기 핑·깃발 페널티) 노드: boards/<matchId>/events (childAdded 구독)
    private var eventsRef: DatabaseReference?
    private var eventsHandle: DatabaseHandle?
    #endif

    /// 게임 종류 구분자 — 같은 종류끼리만 매칭한다(미니스위퍼="mine", 보물찾기="treasure").
    /// 같은 `matches` 컬렉션을 쓰되 claim에서 kind가 다른 방은 건너뛴다.
    private let kind: String

    init(kind: String = "mine") {
        self.kind = kind
    }

    // MARK: - 인증

    /// 보안 규칙이 auth != null 을 요구하므로, 모든 읽기/쓰기 전에 익명 로그인을 보장한다.
    /// 앱 시작 시 미리 로그인하지만(AppDelegate), 네트워크가 느려 아직이면 여기서 기다린다.
    private func ensureSignedIn() async throws {
        #if canImport(FirebaseAuth)
        if Auth.auth().currentUser == nil {
            _ = try await Auth.auth().signInAnonymously()
        }
        #endif
    }

    // MARK: - 매칭

    func find(difficulty: Difficulty, rule: RaceRule) async throws -> MatchInfo {
        try await ensureSignedIn()
        // 1) 같은 난이도의 대기 매치 검색 → 점유 시도 (규칙이 같은 방만 점유)
        let waiting = try await db.collection("matches")
            .whereField("status", isEqualTo: "waiting")
            .whereField("difficulty", isEqualTo: difficulty.rawValue)
            .limit(to: 8)
            .getDocuments()

        for doc in waiting.documents {
            if let info = try await claim(doc, desiredRule: rule) {
                return info
            }
        }

        // 2) 점유할 매치가 없으면 내 규칙으로 새 방을 만들고 상대 입장을 기다린다.
        //    (스피드/지뢰 대결은 서로 다른 게임이라 같은 규칙끼리만 자동 매칭된다)
        return try await hostAndWait(difficulty: difficulty, roomCode: nil, rule: rule)
    }

    // MARK: - 방 코드(친구 초대)

    /// 방을 만들고 코드를 발급(onRoomCode)한 뒤, 코드로 들어온 상대를 기다린다.
    func createRoom(difficulty: Difficulty, rule: RaceRule) async throws -> MatchInfo {
        try await ensureSignedIn()
        // 코드는 네트워크 왕복 전에 즉시 발급해 화면에 띄운다.
        // (예전엔 사전 중복검사 쿼리를 먼저 돌렸는데, 명명된 DB에서 그 읽기가 느리거나 멈추면
        //  코드가 아예 안 떠서 "상대 대기"만 도는 문제가 있었다. 사전 검사를 없앤다.)
        // 6자리(혼동 글자 제외 30종) 코드라 동시 대기방 충돌 확률은 무시할 수준이고,
        // 설령 겹쳐도 참가자가 먼저 비어 있는 방을 점유하므로 안전하다.
        let code = RoomCode.generate()
        onRoomCode?(code)
        return try await hostAndWait(difficulty: difficulty, roomCode: code, rule: rule)
    }

    /// 코드로 대기 중인 방을 찾아 점유한다.
    func joinRoom(code: String) async throws -> MatchInfo {
        try await ensureSignedIn()
        let normalized = RoomCode.normalize(code)
        // roomCode 단일 필드로만 조회한다(복합 쿼리는 명명된 DB에서 종종 0건을 돌려줘 방을 못 찾았다).
        // status="waiting" 여부는 claim()이 어차피 검사하므로 거기에 맡긴다.
        // 방 만들기 직후 문서 전파가 늦을 수 있어 몇 번 재시도한다.
        var sawRoom = false
        for attempt in 0..<4 {
            let found = try await db.collection("matches")
                .whereField("roomCode", isEqualTo: normalized)
                .limit(to: 8)
                .getDocuments()
            if !found.documents.isEmpty { sawRoom = true }
            for doc in found.documents {
                if let info = try await claim(doc) { return info }
            }
            if attempt < 3 { try? await Task.sleep(nanoseconds: 700_000_000) }
        }
        // 방을 끝내 못 봤으면 코드 오류, 봤지만 점유 못 했으면 이미 찬 방.
        throw sawRoom ? MatchError.roomFull : MatchError.roomNotFound
    }

    /// 대기 매치를 점유한다. 다른 사람이 먼저 잡았으면 nil.
    /// 명명된 DB에서 단일 `getDocument`/`runTransaction`이 오작동(문서를 못 읽음)하므로,
    /// **쿼리가 이미 가져온 스냅샷 데이터**를 그대로 쓰고 쓰기(updateData, 정상)로만 점유한다.
    /// `desiredRule`이 주어지면(자동 매칭) 규칙이 다른 방은 건너뛴다. 코드 참가는 nil이라 규칙 무관.
    private func claim(_ doc: QueryDocumentSnapshot, desiredRule: RaceRule? = nil) async throws -> MatchInfo? {
        let status = doc.get("status") as? String
        let rule = RaceRule(rawValue: doc.get("rule") as? String ?? "speed") ?? .speed
        let docKind = doc.get("kind") as? String ?? "mine"   // 옛 문서엔 kind 없음 → "mine"
        guard docKind == kind,                               // 다른 종류(보물↔미니스위퍼)는 섞이지 않게
              status == "waiting",
              desiredRule == nil || desiredRule == rule,
              let hostId = doc.get("hostId") as? String, hostId != myId,
              let seedNum = doc.get("seed") as? NSNumber,
              let diffRaw = doc.get("difficulty") as? String,
              let difficulty = Difficulty(rawValue: diffRaw),
              let safeR = (doc.get("safeR") as? NSNumber)?.intValue,
              let safeC = (doc.get("safeC") as? NSNumber)?.intValue
        else { return nil }

        // self.db 기준으로 레퍼런스를 재구성(쓰기는 명명된 DB에서 정상 동작)
        let ref = db.collection("matches").document(doc.documentID)
        try await ref.updateData([
            "status": "active",
            "guestId": myId,
            "players.\(myId)": ["name": myName, "progress": 0, "phase": "playing", "elapsed": 0, "score": 0]
        ])

        matchRef = ref
        opponentId = hostId
        let players = doc.get("players") as? [String: Any]
        let hostName = (players?[hostId] as? [String: Any])?["name"] as? String ?? "상대"
        return MatchInfo(seed: UInt64(bitPattern: seedNum.int64Value),
                         difficulty: difficulty, safeR: safeR, safeC: safeC,
                         opponentName: hostName, rule: rule)
    }

    /// 새 매치를 만들고(status=waiting) 상대(guest)가 들어올 때까지 대기한다.
    /// roomCode가 있으면 코드 기반(친구 초대) 방, nil이면 자동 대기열 방.
    private func hostAndWait(difficulty: Difficulty, roomCode: String?, rule: RaceRule) async throws -> MatchInfo {
        let seed = Int64.random(in: 0...Int64.max)
        let safeR = difficulty.rows / 2
        let safeC = difficulty.cols / 2
        let ref = db.collection("matches").document()
        matchRef = ref

        var data: [String: Any] = [
            "status": "waiting",
            "kind": kind,
            "difficulty": difficulty.rawValue,
            "seed": seed,
            "safeR": safeR,
            "safeC": safeC,
            "rule": rule.rawValue,
            "hostId": myId,
            "createdAt": FieldValue.serverTimestamp(),
            "players": [myId: ["name": myName, "progress": 0, "phase": "playing", "elapsed": 0, "score": 0]]
        ]
        if let roomCode { data["roomCode"] = roomCode }
        try await ref.setData(data)

        // 상대가 들어와 status=active 가 될 때까지 스냅샷 리스너로 대기.
        // 상대 id·이름을 리스너 스냅샷에서 바로 얻는다(명명된 DB 단일 getDocument 회피).
        let (guestId, oppName): (String, String) = try await withCheckedThrowingContinuation { cont in
            var resumed = false
            let reg = ref.addSnapshotListener { snap, err in
                if let err {
                    if !resumed { resumed = true; cont.resume(throwing: err) }
                    return
                }
                guard let snap, snap.exists,
                      snap.get("status") as? String == "active",
                      let gid = snap.get("guestId") as? String
                else { return }
                let players = snap.get("players") as? [String: Any]
                let name = (players?[gid] as? [String: Any])?["name"] as? String ?? "상대"
                if !resumed { resumed = true; cont.resume(returning: (gid, name)) }
            }
            self.listener = reg
        }
        listener?.remove(); listener = nil
        opponentId = guestId

        return MatchInfo(seed: UInt64(bitPattern: seed),
                         difficulty: difficulty, safeR: safeR, safeC: safeC,
                         opponentName: oppName, rule: rule, isHost: true)
    }

    // MARK: - 레이스 동기화

    func beginRace() {
        guard let ref = matchRef else { return }
        listener?.remove()
        listener = ref.addSnapshotListener { [weak self] snap, _ in
            guard let self, let snap, snap.exists else { return }

            // 상대 진행/점수(진행바·존재 표시용) — 지연에 둔감해 Firestore로 충분.
            if let oppId = self.opponentId,
               let players = snap.get("players") as? [String: Any],
               let opp = players[oppId] as? [String: Any] {
                // 상대가 매치에서 나간 경우(부전승): 패배(지뢰 밟음)와 구분해 즉시 승리 처리한다.
                if (opp["phase"] as? String) == "left" {
                    self.opponentDone = true
                    self.onOpponentLeft?()
                    return
                }
                let status = OpponentStatus(
                    progress: (opp["progress"] as? NSNumber)?.doubleValue ?? 0,
                    phase: RacerPhase(key: opp["phase"] as? String),
                    elapsed: (opp["elapsed"] as? NSNumber)?.intValue ?? 0,
                    score: (opp["score"] as? NSNumber)?.intValue ?? 0
                )
                if status.phase != .playing { self.opponentDone = true }
                self.onOpponent?(status)
            }

            #if !canImport(FirebaseDatabase)
            // RTDB가 없을 때만 Firestore에서 공유 보드를 읽는다(폴백).
            self.emitBoardFromFirestore(snap)
            #endif
        }

        #if canImport(FirebaseDatabase)
        observeBoardRTDB()
        observeEventsRTDB()
        #endif
    }

    #if !canImport(FirebaseDatabase)
    /// Firestore 문서에서 공유 보드 상태를 파싱해 전달(폴백 경로).
    private func emitBoardFromFirestore(_ snap: DocumentSnapshot) {
        guard let onBoard = onRemoteBoard else { return }
        var board = SharedBoardState()
        board.revealed = (snap.get("revealed") as? [Int]) ?? []
        board.exploded = (snap.get("exploded") as? [Int]) ?? []
        if let flags = snap.get("flags") as? [String: String] {
            for (key, owner) in flags {
                guard let idx = Int(key) else { continue }
                if owner == myId { board.myFlags.append(idx) } else { board.oppFlags.append(idx) }
            }
        }
        onBoard(board)
    }
    #endif

    #if canImport(FirebaseDatabase)
    private var boardNode: DatabaseReference? {
        guard let id = matchRef?.documentID else { return nil }
        if let ref = boardRef { return ref }
        boardRef = Database.database().reference().child("boards").child(id)
        return boardRef
    }

    /// RTDB의 공유 보드 노드를 구독해 변경 시 SharedBoardState로 전달(빠른 실시간 경로).
    private func observeBoardRTDB() {
        guard let node = boardNode else { return }
        if let h = boardHandle { node.removeObserver(withHandle: h) }
        boardHandle = node.observe(.value) { [weak self] snap in
            guard let self, let onBoard = self.onRemoteBoard else { return }
            var board = SharedBoardState()
            // RTDB는 노드 키가 모두 숫자이고 0..max 중 절반 이상이 차면 그 노드를 JSON '배열'로
            // 변환해 돌려준다. 그러면 `.value as? [String: Any]`가 nil이 되어 후반(보드가 꽉 찰수록)
            // 열림 동기화가 통째로 끊긴다. children을 순회하며 key를 읽으면 딕셔너리/배열 양쪽 모두에서
            // 올바른 인덱스를 얻으므로 이 변환에 영향받지 않는다.
            for case let child as DataSnapshot in snap.childSnapshot(forPath: "reveal").children {
                if let idx = Int(child.key) { board.revealed.append(idx) }
            }
            for case let child as DataSnapshot in snap.childSnapshot(forPath: "exploded").children {
                if let idx = Int(child.key) { board.exploded.append(idx) }
            }
            for case let child as DataSnapshot in snap.childSnapshot(forPath: "flags").children {
                guard let idx = Int(child.key) else { continue }
                if (child.value as? String) == self.myId { board.myFlags.append(idx) }
                else { board.oppFlags.append(idx) }
            }
            onBoard(board)
        }
    }

    /// 협동 이벤트 노드(childAdded)를 구독해 파트너의 확성기 핑/깃발 페널티를 받는다.
    /// childAdded는 붙는 순간 기존 자식도 한 번씩 주지만, from!=myId 필터로 내 이벤트는 무시한다.
    private func observeEventsRTDB() {
        guard let node = boardNode?.child("events") else { return }
        eventsRef = node
        if let h = eventsHandle { node.removeObserver(withHandle: h) }
        eventsHandle = node.observe(.childAdded) { [weak self] snap in
            guard let self,
                  let dict = snap.value as? [String: Any],
                  let from = dict["from"] as? String, from != self.myId,
                  let type = dict["type"] as? String else { return }
            switch type {
            case "ping":    if let idx = (dict["idx"] as? NSNumber)?.intValue { self.onPing?(idx) }
            case "penalty": self.onFlagPenalty?()
            default:        break
            }
        }
    }
    #endif

    func report(progress: Double, phase: RacerPhase, elapsed: Int, score: Int) {
        guard let ref = matchRef else { return }
        ref.updateData([
            "players.\(myId).progress": progress,
            "players.\(myId).phase": phase.key,
            "players.\(myId).elapsed": elapsed,
            "players.\(myId).score": score
        ])
    }

    // MARK: - 지뢰 대결(공유 보드) 동기화

    /// 내가 연 칸들을 공유한다. RTDB가 있으면 빠른 경로, 없으면 Firestore 폴백.
    func pushReveal(_ safe: [Int], exploded: [Int]) {
        guard !safe.isEmpty || !exploded.isEmpty else { return }
        #if canImport(FirebaseDatabase)
        guard let node = boardNode else { return }
        var updates: [String: Any] = [:]
        for idx in safe { updates["reveal/\(idx)"] = true }
        for idx in exploded { updates["exploded/\(idx)"] = true }
        node.updateChildValues(updates)
        #else
        guard let ref = matchRef else { return }
        var data: [String: Any] = [:]
        if !safe.isEmpty { data["revealed"] = FieldValue.arrayUnion(safe) }
        if !exploded.isEmpty { data["exploded"] = FieldValue.arrayUnion(exploded) }
        ref.updateData(data)
        #endif
    }

    /// 내 깃발을 꽂거나(내 id로 점유) 뺀다(삭제). RTDB 우선, 없으면 Firestore.
    func pushFlag(_ index: Int, set: Bool) {
        #if canImport(FirebaseDatabase)
        guard let node = boardNode else { return }
        node.child("flags").child("\(index)").setValue(set ? myId : nil)
        #else
        guard let ref = matchRef else { return }
        ref.updateData(["flags.\(index)": set ? myId : FieldValue.delete()])
        #endif
    }

    /// 협동: 내가 도달한 확성기 위치(셀 인덱스)를 이벤트 노드에 push(파트너가 화살표로 받음).
    func pushPing(_ index: Int) {
        #if canImport(FirebaseDatabase)
        guard let node = boardNode?.child("events") else { return }
        node.childByAutoId().setValue(["from": myId, "type": "ping", "idx": index])
        #endif
    }

    /// 협동: 내가 지뢰를 밟았음을 이벤트 노드에 push(파트너가 받아 깃발 1개를 떨어뜨림).
    func pushFlagPenalty() {
        #if canImport(FirebaseDatabase)
        guard let node = boardNode?.child("events") else { return }
        node.childByAutoId().setValue(["from": myId, "type": "penalty"])
        #endif
    }

    func leave() {
        listener?.remove(); listener = nil
        let ref = matchRef
        // 나 말고 아무도 안 남았으면(상대 없는 대기방이거나 상대도 이미 끝/나감) 문서·보드를 통째로 삭제한다.
        // 상대가 아직 플레이 중이면 삭제 대신 "나감" 표시만 해서 상대 화면에 알리고,
        // 정리는 마지막에 나가는 쪽이 하도록 둔다(상대가 내 "나감"을 보면 opponentDone=true가 됨).
        let isLast = (opponentId == nil) || opponentDone

        #if canImport(FirebaseDatabase)
        if let node = boardRef, let h = boardHandle { node.removeObserver(withHandle: h) }
        if let node = eventsRef, let h = eventsHandle { node.removeObserver(withHandle: h) }
        if isLast, let id = ref?.documentID {
            Database.database().reference().child("boards").child(id).removeValue()
        }
        boardHandle = nil; boardRef = nil
        eventsHandle = nil; eventsRef = nil
        #endif

        if let ref {
            if isLast {
                ref.delete()
            } else {
                ref.updateData(["players.\(myId).phase": "left"])
            }
        }
        matchRef = nil
        opponentId = nil
        opponentDone = false
    }

}

private extension RacerPhase {
    init(key: String?) {
        switch key {
        case "won": self = .won
        case "lost", "left": self = .lost
        default: self = .playing
        }
    }
    var key: String {
        switch self {
        case .playing: return "playing"
        case .won: return "won"
        case .lost: return "lost"
        }
    }
}
#endif
