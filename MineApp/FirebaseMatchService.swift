import Foundation

// 이 파일은 Firebase SDK(FirebaseFirestore)가 프로젝트에 추가되면 자동으로 컴파일된다.
// SDK가 없는 동안에는 #if canImport 가드로 전체가 비활성화되어 빌드에 영향이 없다.
// (SDK 추가 후 첫 컴파일에서 API 시그니처를 한 번 점검/조정할 수 있음)

#if canImport(FirebaseFirestore)
import FirebaseFirestore

/// Firestore 기반 실시간 매치메이킹 + 레이스 동기화.
/// `matches` 컬렉션의 대기열에서 같은 난이도 상대를 찾아 매칭하고,
/// 매치 문서의 players 맵으로 진행률/결과를 주고받는다.
@MainActor
final class FirebaseMatchService: MatchService {
    var onOpponent: ((OpponentStatus) -> Void)?

    private let db = Firestore.firestore()
    private let myId = UUID().uuidString
    private let myName = FirebaseMatchService.randomName()
    private var matchRef: DocumentReference?
    private var opponentId: String?
    private var listener: ListenerRegistration?

    // MARK: - 매칭

    func find(difficulty: Difficulty) async throws -> MatchInfo {
        // 1) 같은 난이도의 대기 매치 검색 → 트랜잭션으로 점유 시도
        let waiting = try await db.collection("matches")
            .whereField("status", isEqualTo: "waiting")
            .whereField("difficulty", isEqualTo: difficulty.rawValue)
            .limit(to: 8)
            .getDocuments()

        for doc in waiting.documents {
            if let info = try await claim(doc.reference) {
                return info
            }
        }

        // 2) 점유할 매치가 없으면 새로 만들고 상대 입장을 기다린다
        return try await hostAndWait(difficulty: difficulty)
    }

    /// 대기 매치를 트랜잭션으로 점유한다. 다른 사람이 먼저 잡았으면 nil.
    private func claim(_ ref: DocumentReference) async throws -> MatchInfo? {
        let result = try await db.runTransaction { txn, errorPtr -> Any? in
            do {
                let snap = try txn.getDocument(ref)
                guard snap.get("status") as? String == "waiting",
                      let hostId = snap.get("hostId") as? String, hostId != self.myId
                else { return nil }

                txn.updateData([
                    "status": "active",
                    "guestId": self.myId,
                    "players.\(self.myId)": ["name": self.myName, "progress": 0, "phase": "playing", "elapsed": 0]
                ], forDocument: ref)

                let players = snap.get("players") as? [String: Any]
                let hostName = (players?[hostId] as? [String: Any])?["name"] as? String ?? "상대"
                return [
                    "seed": snap.get("seed") ?? 0,
                    "difficulty": snap.get("difficulty") ?? "",
                    "safeR": snap.get("safeR") ?? 0,
                    "safeC": snap.get("safeC") ?? 0,
                    "hostId": hostId,
                    "hostName": hostName
                ]
            } catch {
                errorPtr?.pointee = error as NSError
                return nil
            }
        }

        guard let data = result as? [String: Any],
              let seedNum = data["seed"] as? NSNumber,
              let diffRaw = data["difficulty"] as? String,
              let difficulty = Difficulty(rawValue: diffRaw),
              let safeR = (data["safeR"] as? NSNumber)?.intValue,
              let safeC = (data["safeC"] as? NSNumber)?.intValue,
              let hostId = data["hostId"] as? String
        else { return nil }

        matchRef = ref
        opponentId = hostId
        return MatchInfo(seed: UInt64(bitPattern: seedNum.int64Value),
                         difficulty: difficulty, safeR: safeR, safeC: safeC,
                         opponentName: data["hostName"] as? String ?? "상대")
    }

    /// 새 매치를 만들고(status=waiting) 상대(guest)가 들어올 때까지 대기한다.
    private func hostAndWait(difficulty: Difficulty) async throws -> MatchInfo {
        let seed = Int64.random(in: 0...Int64.max)
        let safeR = difficulty.rows / 2
        let safeC = difficulty.cols / 2
        let ref = db.collection("matches").document()
        matchRef = ref

        try await ref.setData([
            "status": "waiting",
            "difficulty": difficulty.rawValue,
            "seed": seed,
            "safeR": safeR,
            "safeC": safeC,
            "hostId": myId,
            "createdAt": FieldValue.serverTimestamp(),
            "players": [myId: ["name": myName, "progress": 0, "phase": "playing", "elapsed": 0]]
        ])

        // 상대가 들어와 status=active 가 될 때까지 스냅샷 리스너로 대기
        let guestId: String = try await withCheckedThrowingContinuation { cont in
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
                if !resumed { resumed = true; cont.resume(returning: gid) }
            }
            self.listener = reg
        }
        listener?.remove(); listener = nil
        opponentId = guestId

        let snap = try await ref.getDocument()
        let players = snap.get("players") as? [String: Any]
        let oppName = (players?[guestId] as? [String: Any])?["name"] as? String ?? "상대"

        return MatchInfo(seed: UInt64(bitPattern: seed),
                         difficulty: difficulty, safeR: safeR, safeC: safeC,
                         opponentName: oppName)
    }

    // MARK: - 레이스 동기화

    func beginRace() {
        guard let ref = matchRef else { return }
        listener?.remove()
        listener = ref.addSnapshotListener { [weak self] snap, _ in
            guard let self,
                  let snap, snap.exists,
                  let oppId = self.opponentId,
                  let players = snap.get("players") as? [String: Any],
                  let opp = players[oppId] as? [String: Any]
            else { return }

            let status = OpponentStatus(
                progress: (opp["progress"] as? NSNumber)?.doubleValue ?? 0,
                phase: RacerPhase(key: opp["phase"] as? String),
                elapsed: (opp["elapsed"] as? NSNumber)?.intValue ?? 0
            )
            self.onOpponent?(status)
        }
    }

    func report(progress: Double, phase: RacerPhase, elapsed: Int) {
        guard let ref = matchRef else { return }
        ref.updateData([
            "players.\(myId).progress": progress,
            "players.\(myId).phase": phase.key,
            "players.\(myId).elapsed": elapsed
        ])
    }

    func leave() {
        listener?.remove(); listener = nil
        if let ref = matchRef {
            ref.updateData(["players.\(myId).phase": "left"])
        }
        matchRef = nil
        opponentId = nil
    }

    private static func randomName() -> String {
        ["지뢰왕", "폭탄해체가", "깃발장인", "마인스위퍼", "스피드러너", "9초컷"].randomElement()!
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
