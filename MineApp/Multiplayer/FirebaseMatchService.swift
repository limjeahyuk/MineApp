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
    // 기기 고유 ID(영구). 인스턴스마다 랜덤이면, 방금 나간 내 대기방(삭제 전파 전)을 "남의 방"으로
    // 착각해 다시 점유(내 방에 내가 들어감 → 상대 없이 혼자)한다. 영구 ID면 claim의 hostId!=myId가 막는다.
    private let myId: String
    // 환경설정에서 정한 사용자 닉네임을 상대에게 보여준다(랜덤 이름이 아니라).
    private let myName = RankingStore.shared.nickname
    // 내가 장착한 칭호 — 상대 화면의 내 닉네임 밑에 배지로 보인다. 미착용이면 "".
    private let myTitle = RankingStore.shared.equippedTitleName
    private var matchRef: DocumentReference?
    private var opponentId: String?
    // 내가 방을 만든 쪽(호스트)인지. 재대결 때 호스트만 새 시드를 써서 양쪽이 같은 보드를 받게 한다.
    private var isHost = false
    // 현재 라운드 번호(0=첫 판). 재대결 핸드셰이크가 라운드별로 진행돼 스테일 신호에 흔들리지 않게 한다.
    private var round = 0
    // 상대가 끝났는지(이김/짐/나감) 추적. leave() 때 "내가 마지막"인지 판단해 문서를 삭제할지 결정한다.
    private var opponentDone = false
    private var listener: ListenerRegistration?
    // 재대결 대기를 깨우는 연속체 — 양쪽 합의(새 라운드) 시 성공, 상대 이탈/취소 시 throw로 깨운다.
    private var rematchCont: CheckedContinuation<MatchInfo, Error>?
    // 호스트가 한 라운드를 중복으로 advance(서로 다른 시드 두 번 쓰기)하지 않도록 막는 가드.
    private var lastAdvancedRound = 0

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

    init(kind: String = "mine", deviceIdOverride: String? = nil) {
        self.kind = kind
        // 실제 사용: 영구 기기 ID. 테스트(한 기기에서 호스트/게스트 2개)만 override로 서로 다른 ID를 준다.
        self.myId = deviceIdOverride ?? RankingStore.shared.deviceId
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
        // 1) 이미 대기 중인 같은 난이도·규칙 방이 있으면 바로 점유(가장 흔한 빠른 경로).
        if let claimed = try await scanAndClaim(difficulty: difficulty, rule: rule, hostRoom: nil) {
            return claimed.info
        }
        // 2) 없으면 내 방을 만들고 기다리되, 기다리는 동안 큐를 주기적으로 다시 훑는다.
        //    → 두 사람이 거의 동시에 "상대 찾기"를 눌러 서로의 방을 못 보고 둘 다 호스트로
        //      무한 대기하던 교착을 푼다(작은 방 id를 가진 쪽이 상대 방을 점유한다).
        //    → 90초 안에 아무도 없으면 무한 로딩 대신 친절한 실패(noOpponent)로 끝낸다.
        return try await hostAndWait(difficulty: difficulty, roomCode: nil, rule: rule,
                                     rescan: true, waitTimeout: 90)
    }

    /// 대기열에서 같은 난이도·규칙 방을 찾아 점유 시도. 점유하면 (MatchInfo, 점유한 방 ref), 없으면 nil.
    /// `hostRoom`이 있으면(내가 이미 호스트로 대기 중) 내 방 id보다 '큰' 방만 점유한다.
    /// → 거의 동시에 방을 만든 두 호스트가 서로를 점유해 매치가 둘로 갈라지는 걸 막는다(작은 id만 점유자).
    private func scanAndClaim(difficulty: Difficulty, rule: RaceRule,
                              hostRoom: DocumentReference?) async throws -> (info: MatchInfo, room: DocumentReference)? {
        let waiting = try await db.collection("matches")
            .whereField("status", isEqualTo: "waiting")
            .whereField("difficulty", isEqualTo: difficulty.rawValue)
            .limit(to: 8)
            .getDocuments()
        for doc in waiting.documents {
            if let hostRoom, doc.documentID <= hostRoom.documentID { continue }   // 타이브레이커
            if isStale(doc) { continue }                                          // 유령(상대 없는 오래된) 방 회피
            if let info = try await claim(doc, desiredRule: rule) {
                return (info, db.collection("matches").document(doc.documentID))
            }
        }
        return nil
    }

    /// 오래 방치된 대기방(호스트가 강제종료 등으로 사라진 유령 방)인지.
    /// 랜덤매칭 대기방은 90초면 호스트가 스스로 삭제하므로, 그보다 넉넉한 180초를 넘긴 방은 유령으로 본다.
    /// createdAt이 아직 서버에 안 찍혔으면(방금 생성) 최신으로 간주해 거르지 않는다.
    private func isStale(_ doc: QueryDocumentSnapshot) -> Bool {
        guard let ts = doc.get("createdAt") as? Timestamp else { return false }
        return Date().timeIntervalSince(ts.dateValue()) > 180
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
        // 코드 초대는 친구가 joinRoom(code)로 들어오므로 재훑기/타임아웃 없이 입장만 기다린다.
        return try await hostAndWait(difficulty: difficulty, roomCode: code, rule: rule,
                                     rescan: false, waitTimeout: nil)
    }

    /// 코드로 대기 중인 방을 찾아 점유한다.
    /// 명명된 DB의 읽기가 간헐적으로 응답하지 않으면(아래 createRoom 주석 참고) 조회가 끝나지 않아
    /// 코드 참가가 무한 로딩에 빠진다. 일정 시간 안에 못 찾으면(또는 멈추면) "없는 방"으로 처리해
    /// 사용자에게 알린다 — 잘못된 코드를 넣었을 때 로딩만 도는 문제를 막는다.
    func joinRoom(code: String) async throws -> MatchInfo {
        let normalized = RoomCode.normalize(code)
        return try await firstResult(timeout: 10) {
            try await self.ensureSignedIn()
            return try await self.lookupRoom(code: normalized)
        }
    }

    /// roomCode로 대기 방을 조회·점유한다.
    /// roomCode 단일 필드로만 조회한다(복합 쿼리는 명명된 DB에서 종종 0건을 돌려줘 방을 못 찾았다).
    /// status="waiting" 여부는 claim()이 어차피 검사하므로 거기에 맡긴다.
    /// 방 만들기 직후 문서 전파가 늦을 수 있어 몇 번 재시도한다.
    private func lookupRoom(code normalized: String) async throws -> MatchInfo {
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

    /// `work`를 실행하되 `seconds`초 안에 끝나지 않으면 결과를 기다리지 않고 roomNotFound를 던진다.
    /// Firestore의 async 래퍼는 Task 취소를 따르지 않아 구조적 동시성(task group)으로는 멈춘 읽기를
    /// 풀 수 없다(scope 종료 시 끝나지 않은 자식을 기다리다 같이 멈춘다). 그래서 작업과 타이머를 따로
    /// 띄우고 먼저 끝난 쪽으로 이어가며(@MainActor에서 단일 resume 보장), 멈춘 작업은 그대로 버린다.
    private func firstResult(timeout seconds: Double,
                             _ work: @escaping @Sendable () async throws -> MatchInfo) async throws -> MatchInfo {
        let latch = ResumeLatch()
        return try await withCheckedThrowingContinuation { (cont: CheckedContinuation<MatchInfo, Error>) in
            Task { @MainActor in
                do {
                    let info = try await work()
                    if latch.claim() { cont.resume(returning: info) }
                } catch {
                    if latch.claim() { cont.resume(throwing: error) }
                }
            }
            Task { @MainActor in
                try? await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
                if latch.claim() { cont.resume(throwing: MatchError.roomNotFound) }
            }
        }
    }

    /// 먼저 도착한 경쟁자(작업 완료 / 타임아웃)만 continuation을 한 번 resume하도록 하는 일회용 빗장.
    /// 두 Task가 모두 @MainActor에서만 claim()을 호출하므로 직렬화돼 경쟁이 없다.
    @MainActor private final class ResumeLatch {
        private var used = false
        /// 이미 누군가 resume했는지(폴링 루프가 더 돌지 말지 판단용). claim과 달리 소비하지 않는다.
        var isClaimed: Bool { used }
        func claim() -> Bool {
            guard !used else { return false }
            used = true
            return true
        }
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
            "players.\(myId)": ["name": myName, "title": myTitle, "progress": 0, "phase": "playing", "elapsed": 0, "score": 0]
        ])

        matchRef = ref
        opponentId = hostId
        isHost = false                                       // 코드/대기열로 들어온 쪽 = 게스트
        round = 0
        let players = doc.get("players") as? [String: Any]
        let hostName = (players?[hostId] as? [String: Any])?["name"] as? String ?? "상대"
        let hostTitle = (players?[hostId] as? [String: Any])?["title"] as? String ?? ""
        return MatchInfo(seed: UInt64(bitPattern: seedNum.int64Value),
                         difficulty: difficulty, safeR: safeR, safeC: safeC,
                         opponentName: hostName, rule: rule, opponentTitle: hostTitle)
    }

    /// 새 매치를 만들고(status=waiting) 상대(guest)가 들어올 때까지 대기한다.
    /// roomCode가 있으면 코드 기반(친구 초대) 방, nil이면 자동 대기열 방.
    ///
    /// 세 경로를 래치(ResumeLatch)로 경쟁시켜 '먼저 끝난 쪽'으로 이어간다(@MainActor에서 단일 resume 보장).
    /// Firestore async 읽기는 Task 취소를 따르지 않아(firstResult 주석 참고) 멈춘 읽기를 구조적으로 끊을 수
    /// 없으므로, 각 경로를 따로 띄우고 멈춘 작업은 그대로 버린다.
    ///  (A) 푸시: 내 방에 상대가 입장(status=active)하면 내가 호스트로 매칭.
    ///  (B) 재훑기(rescan): 큐를 주기적으로 다시 훑어, 거의 동시에 방을 만든 다른 호스트를 점유한다
    ///      → 둘 다 호스트로 무한 대기하던 교착을 푼다(작은 id가 점유자=게스트, 큰 id가 호스트).
    ///  (C) 타임아웃(waitTimeout): 제한 시간 내 아무도 없으면 noOpponent로 끝내 무한 로딩을 막는다(nil=무제한).
    private func hostAndWait(difficulty: Difficulty, roomCode: String?, rule: RaceRule,
                             rescan: Bool, waitTimeout: Double?) async throws -> MatchInfo {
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
            "players": [myId: ["name": myName, "title": myTitle, "progress": 0, "phase": "playing", "elapsed": 0, "score": 0]]
        ]
        if let roomCode { data["roomCode"] = roomCode }
        try await ref.setData(data)

        let latch = ResumeLatch()
        return try await withCheckedThrowingContinuation { (cont: CheckedContinuation<MatchInfo, Error>) in
            // (A) 내 방에 상대가 입장하면(status=active) 내가 호스트.
            //     상대 id·이름을 스냅샷에서 바로 얻는다(명명된 DB 단일 getDocument 회피).
            let reg = ref.addSnapshotListener { [weak self] snap, err in
                guard let self else { return }
                if let err {
                    if latch.claim() { self.listener?.remove(); self.listener = nil; cont.resume(throwing: err) }
                    return
                }
                guard let snap, snap.exists,
                      snap.get("status") as? String == "active",
                      let gid = snap.get("guestId") as? String
                else { return }
                let players = snap.get("players") as? [String: Any]
                let name = (players?[gid] as? [String: Any])?["name"] as? String ?? "상대"
                let title = (players?[gid] as? [String: Any])?["title"] as? String ?? ""
                guard latch.claim() else { return }
                self.listener?.remove(); self.listener = nil
                self.matchRef = ref
                self.opponentId = gid
                self.isHost = true
                self.round = 0
                cont.resume(returning: MatchInfo(seed: UInt64(bitPattern: seed),
                                                 difficulty: difficulty, safeR: safeR, safeC: safeC,
                                                 opponentName: name, rule: rule, isHost: true,
                                                 opponentTitle: title))
            }
            self.listener = reg

            // (B) 큐를 주기적으로 다시 훑어 동시에 방을 만든 다른 호스트를 점유한다(작은 id만 점유자).
            if rescan {
                Task { @MainActor in
                    while !latch.isClaimed {
                        try? await Task.sleep(nanoseconds: 1_000_000_000)
                        if latch.isClaimed { return }
                        guard let claimed = try? await self.scanAndClaim(difficulty: difficulty, rule: rule,
                                                                         hostRoom: ref) else { continue }
                        if latch.claim() {
                            // 내가 게스트로 매칭됨(claim()이 matchRef/opponentId/isHost 설정). 내 대기방은 정리.
                            self.listener?.remove(); self.listener = nil
                            try? await ref.delete()
                            cont.resume(returning: claimed.info)
                        } else {
                            // 거의 동시에 내 방에도 입장 → 호스트로 이미 확정. 방금 점유한 방은 대기로 되돌린다.
                            // 승자가 self 상태를 올바르게 세팅했으므로 self는 건드리지 않고 서버 문서만 복구한다.
                            try? await claimed.room.updateData([
                                "status": "waiting",
                                "guestId": FieldValue.delete(),
                                "players.\(self.myId)": FieldValue.delete()
                            ])
                        }
                        return
                    }
                }
            }

            // (C) 제한 시간 초과 → 무한 로딩 대신 친절한 실패로 끝낸다.
            if let waitTimeout {
                Task { @MainActor in
                    try? await Task.sleep(nanoseconds: UInt64(waitTimeout * 1_000_000_000))
                    guard latch.claim() else { return }
                    self.listener?.remove(); self.listener = nil
                    try? await ref.delete()
                    self.matchRef = nil
                    cont.resume(throwing: MatchError.noOpponent)
                }
            }
        }
    }

    // MARK: - 재대결(같은 상대와 한 판 더)

    /// 양쪽이 모두 "다시하기"를 누르면 같은 매치 문서에서 새 시드로 재시작한다.
    /// - 핸드셰이크: 각자 `players.<id>.rematch = 다음 라운드` 를 쓰고, 둘 다 같은 라운드를 원하면
    ///   호스트가 새 시드/라운드를 써(advanceRound) 양쪽이 동일 보드를 받는다.
    /// - 상대가 부전승 화면에서 "나가기"를 누르면(문서 삭제 또는 phase="left") `opponentLeft`로 throw.
    /// - 내가 화면을 닫으면 leave()가 `cancelled`로 대기를 깨운다.
    func rematch() async throws -> MatchInfo {
        // 살아있는 매치(상대 id)가 없으면 같은 상대와 다시 할 수 없다.
        guard let ref = matchRef, let oppId = opponentId else {
            throw MatchError.opponentLeft
        }
        // 이전 레이스 리스너/보드 옵저버는 정리하되 문서·보드 노드는 유지한다.
        listener?.remove(); listener = nil
        #if canImport(FirebaseDatabase)
        if let node = boardRef, let h = boardHandle { node.removeObserver(withHandle: h) }
        if let node = eventsRef, let h = eventsHandle { node.removeObserver(withHandle: h) }
        boardHandle = nil; boardRef = nil           // 다음 라운드에서 새 보드 노드(r<round>)로 다시 만든다
        eventsHandle = nil; eventsRef = nil
        #endif

        let targetRound = round + 1

        // 내 재대결 의사 표시 + 내 상태를 다음 판 준비 상태로 초기화.
        try await ref.updateData([
            "players.\(myId).rematch": targetRound,
            "players.\(myId).progress": 0,
            "players.\(myId).phase": "playing",
            "players.\(myId).elapsed": 0,
            "players.\(myId).score": 0
        ])

        let info: MatchInfo = try await withCheckedThrowingContinuation { cont in
            self.rematchCont = cont
            self.listener = ref.addSnapshotListener { [weak self] snap, err in
                guard let self else { return }
                if let err { self.resolveRematch(throwing: err); return }
                // 문서가 사라짐(상대가 마지막으로 나가며 삭제) → 재대결 불가.
                guard let snap, snap.exists else {
                    self.resolveRematch(throwing: MatchError.opponentLeft); return
                }
                let players = snap.get("players") as? [String: Any]
                let opp = players?[oppId] as? [String: Any]
                // 상대가 "나감" 표시 → 재대결 불가.
                if (opp?["phase"] as? String) == "left" {
                    self.resolveRematch(throwing: MatchError.opponentLeft); return
                }
                // 새 라운드가 이미 시작됨(호스트가 새 시드를 씀) → 같은 보드로 시작.
                let curRound = (snap.get("round") as? NSNumber)?.intValue ?? 0
                if curRound >= targetRound {
                    if let info = self.matchInfo(from: snap, oppId: oppId) {
                        self.resolveRematch(returning: info)
                    }
                    return
                }
                // 양쪽 모두 같은 라운드를 원함 → 호스트가 새 시드/라운드를 쓴다(게스트는 대기).
                // lastAdvancedRound 가드로 호스트가 같은 라운드를 두 번 쓰지(=다른 시드 두 개) 않게 한다.
                let mine = (players?[self.myId] as? [String: Any])?["rematch"] as? NSNumber
                let theirs = opp?["rematch"] as? NSNumber
                if self.isHost, self.lastAdvancedRound < targetRound,
                   mine?.intValue == targetRound, theirs?.intValue == targetRound {
                    self.lastAdvancedRound = targetRound
                    self.advanceRound(ref, oppId: oppId, to: targetRound)
                }
            }
        }

        round = targetRound
        opponentDone = false
        return info
    }

    /// 재대결 대기를 성공으로 깨운다(중복 호출 안전).
    private func resolveRematch(returning info: MatchInfo) {
        guard let cont = rematchCont else { return }
        rematchCont = nil
        listener?.remove(); listener = nil
        cont.resume(returning: info)
    }

    /// 재대결 대기를 오류로 깨운다(상대 이탈/취소 등). 대기 중이 아니면 무동작.
    private func resolveRematch(throwing error: Error) {
        guard let cont = rematchCont else { return }
        rematchCont = nil
        listener?.remove(); listener = nil
        cont.resume(throwing: error)
    }

    /// 호스트가 새 라운드를 연다 — 새 시드를 쓰고 양쪽 진행/재대결 표시를 초기화한다.
    /// 난이도·규칙·시작 안전칸은 그대로(난이도 불변)라 그대로 둔다.
    private func advanceRound(_ ref: DocumentReference, oppId: String, to round: Int) {
        let seed = Int64.random(in: 0...Int64.max)
        ref.updateData([
            "round": round,
            "seed": seed,
            "players.\(myId).rematch": FieldValue.delete(),
            "players.\(oppId).rematch": FieldValue.delete(),
            "players.\(myId).progress": 0, "players.\(myId).phase": "playing",
            "players.\(myId).elapsed": 0, "players.\(myId).score": 0,
            "players.\(oppId).progress": 0, "players.\(oppId).phase": "playing",
            "players.\(oppId).elapsed": 0, "players.\(oppId).score": 0,
            // Firestore 폴백(공유 보드) 경로의 누적 필드 초기화. RTDB 경로는 라운드별 노드라 영향 없음.
            "revealed": FieldValue.delete(),
            "exploded": FieldValue.delete(),
            "flags": FieldValue.delete()
        ])
    }

    /// 매치 문서 스냅샷에서 MatchInfo를 만든다(재대결 후 새 시드 읽기용).
    private func matchInfo(from snap: DocumentSnapshot, oppId: String) -> MatchInfo? {
        guard let seedNum = snap.get("seed") as? NSNumber,
              let diffRaw = snap.get("difficulty") as? String,
              let difficulty = Difficulty(rawValue: diffRaw),
              let safeR = (snap.get("safeR") as? NSNumber)?.intValue,
              let safeC = (snap.get("safeC") as? NSNumber)?.intValue
        else { return nil }
        let rule = RaceRule(rawValue: snap.get("rule") as? String ?? "speed") ?? .speed
        let players = snap.get("players") as? [String: Any]
        let oppName = (players?[oppId] as? [String: Any])?["name"] as? String ?? "상대"
        let oppTitle = (players?[oppId] as? [String: Any])?["title"] as? String ?? ""
        return MatchInfo(seed: UInt64(bitPattern: seedNum.int64Value),
                         difficulty: difficulty, safeR: safeR, safeC: safeC,
                         opponentName: oppName, rule: rule, isHost: isHost,
                         opponentTitle: oppTitle)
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
    // 보드 노드는 라운드별로 분리한다(boards/<id>/r<round>). 재대결 시 새 라운드는 빈 노드라
    // 이전 판의 열린 칸이 새 보드에 섞이지 않는다(rematch()가 boardRef 캐시를 비워 다시 만들게 한다).
    private var boardNode: DatabaseReference? {
        guard let id = matchRef?.documentID else { return nil }
        if let ref = boardRef { return ref }
        boardRef = Database.database().reference().child("boards").child(id).child("r\(round)")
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
        // 재대결 합의를 기다리던 중이라면 취소로 깨워(대기 Task 누수 방지) 화면 닫힘에 맡긴다.
        resolveRematch(throwing: MatchError.cancelled)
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
