import Foundation

// 실제 Firestore에 붙어 방 코드 매칭 + 실시간 동기화를 검증하는 통합 테스트.
// `--matchtest` 인자로 실행하면 RootView가 떠서 한 번 돌리고 종료한다.
// SDK가 없는 빌드에서는 통째로 비활성화된다.
#if canImport(FirebaseFirestore)
import FirebaseFirestore
#if canImport(FirebaseAuth)
import FirebaseAuth
#endif

@MainActor
enum MatchSelfTest {
    /// 호스트/게스트 두 인스턴스로 실제 매칭 라운드트립을 검증한다.
    static func run() async {
        NSLog("MATCHTEST: ── 시작 ──")
        // 한 기기에서 두 인스턴스로 매칭을 흉내내므로, 서로 다른 기기 ID를 명시해야 자기방 회피에 안 걸린다.
        let host = FirebaseMatchService(deviceIdOverride: "selftest_host_\(UUID().uuidString.prefix(6))")
        let guest = FirebaseMatchService(deviceIdOverride: "selftest_guest_\(UUID().uuidString.prefix(6))")

        // 1) 호스트가 방을 만들고 코드를 발급
        var code: String?
        host.onRoomCode = { c in
            code = c
            NSLog("MATCHTEST: 방 코드 발급 = \(c)")
        }
        let hostTask = Task { try await host.createRoom(difficulty: .beginner, rule: .score) }

        // 코드가 나올 때까지 대기(최대 ~10s)
        for _ in 0..<100 where code == nil { try? await Task.sleep(nanoseconds: 100_000_000) }
        guard let roomCode = code else {
            finish("FAIL — 코드 발급 실패(방 생성/네트워크 확인)")
            return
        }

        do {
            // 호스트의 방 생성(setData)이 서버에 자리잡을 시간을 준다(실제 앱은 코드 입력 시간차로 자연 확보).
            try? await Task.sleep(nanoseconds: 2_000_000_000)
            // 2) 게스트가 코드로 참가
            let guestInfo = try await guest.joinRoom(code: roomCode)
            let hostInfo = try await hostTask.value
            NSLog("MATCHTEST: 매칭 성사 — host.seed=\(hostInfo.seed), guest.seed=\(guestInfo.seed)")
            NSLog("MATCHTEST: 규칙 — host.rule=\(hostInfo.rule.rawValue), guest.rule=\(guestInfo.rule.rawValue)")

            guard hostInfo.seed == guestInfo.seed else {
                finish("FAIL — 시드 불일치(양쪽 보드가 달라짐)")
                return
            }
            guard hostInfo.rule == .score && guestInfo.rule == .score else {
                finish("FAIL — 규칙 동기화 실패(지뢰 사냥이 전달 안 됨)")
                return
            }
            // 역할 배정 — 협동("너에게 닿기를")은 호스트=시작점 A, 게스트=시작점 B로 갈리므로
            // 이 구분이 깨지면 둘 다 같은 곳에서 시작한다. 같은 핸드셰이크라 여기서 함께 검증한다.
            guard hostInfo.isHost && !guestInfo.isHost else {
                finish("FAIL — 역할 배정 오류(host.isHost=\(hostInfo.isHost), guest.isHost=\(guestInfo.isHost)) → 협동에서 같은 곳 시작")
                return
            }
            NSLog("MATCHTEST: ✓ 시드·규칙·역할 일치 — 동일 보드 + 호스트/게스트 구분 OK")

            // 3) 실시간 진행률·점수 동기화: 게스트가 보고 → 호스트가 수신하는지
            host.beginRace()
            guest.beginRace()
            var seenProgress: Double = -1
            var seenScore = -1
            host.onOpponent = { status in
                seenProgress = status.progress
                seenScore = status.score
                NSLog("MATCHTEST: host가 받은 상대 진행률=\(status.progress), 점수=\(status.score), phase=\(status.phase)")
            }
            try? await Task.sleep(nanoseconds: 300_000_000)   // 리스너 등록 여유
            guest.report(progress: 0.5, phase: .playing, elapsed: 7, score: 5)

            for _ in 0..<100 where seenScore < 5 { try? await Task.sleep(nanoseconds: 100_000_000) }
            guard seenProgress >= 0.49 && seenScore == 5 else {
                finish("FAIL — 동기화 미수신(진행률=\(seenProgress), 점수=\(seenScore))")
                return
            }
            NSLog("MATCHTEST: ✓ 실시간 동기화 OK (진행률 0.5 + 점수 5 수신)")

            // 4) 공유 보드: 게스트가 칸을 열고 깃발을 꽂으면 호스트가 같은 한 판으로 본다.
            var hostBoard = SharedBoardState()
            host.onRemoteBoard = { b in
                hostBoard = b
                NSLog("MATCHTEST: host 공유보드 수신 — revealed=\(b.revealed.sorted()), oppFlags=\(b.oppFlags.sorted())")
            }
            try? await Task.sleep(nanoseconds: 300_000_000)
            guest.pushReveal([3, 4, 5], exploded: [])
            guest.pushFlag(10, set: true)

            for _ in 0..<100 where !(hostBoard.revealed.contains(5) && hostBoard.oppFlags.contains(10)) {
                try? await Task.sleep(nanoseconds: 100_000_000)
            }
            guard hostBoard.revealed.contains(5) && hostBoard.oppFlags.contains(10) else {
                finish("FAIL — 공유 보드 미동기화(revealed=\(hostBoard.revealed.sorted()), oppFlags=\(hostBoard.oppFlags.sorted()))")
                return
            }
            NSLog("MATCHTEST: ✓ 공유 보드 OK (게스트 열기·깃발이 호스트 화면에 반영, 상대 색으로)")

            // 5) 후반 재현: 칸을 조밀하게 열면 RTDB가 reveal 노드를 JSON '배열'로 변환한다.
            //    이때 `.value as? [String: Any]` 캐스팅이 깨져 후반 열림 동기화가 통째로 끊겼던 버그를
            //    검증한다(중급/고급 후반에 상대 오픈이 안 보이던 증상). 0..49 연속이면 확실히 배열로 변환된다.
            let dense = Array(0...49)
            guest.pushReveal(dense, exploded: [])
            let topIndex = 49
            for _ in 0..<100 where !hostBoard.revealed.contains(topIndex) {
                try? await Task.sleep(nanoseconds: 100_000_000)
            }
            if hostBoard.revealed.contains(topIndex) {
                NSLog("MATCHTEST: ✓ 후반(배열 변환) 열림 동기화 OK — revealed 수=\(hostBoard.revealed.count)")
                finish("PASS — 방 코드 매칭 + 보드/규칙 일치 + 진행률·점수 + 실시간 공유 보드(초반·후반 모두) 정상")
            } else {
                finish("FAIL — 후반 열림 미동기화(RTDB 배열 변환). 받은 revealed=\(hostBoard.revealed.sorted())")
            }
        } catch {
            finish("FAIL — \(error.localizedDescription) [\(error)]")
        }

        host.leave()
        guest.leave()
    }

    private static func finish(_ message: String) {
        NSLog("MATCHTEST: 결과 → \(message)")
        NSLog("MATCHTEST: ── 종료 ──")
        exit(0)
    }
}

// 랭킹(scores) 보안 규칙 검증 — `--rankingtest`.
// 익명 로그인 후 scores에 직접 쓰고(서버 확정) 서버에서 다시 읽어,
// 규칙이 인증 사용자에게 읽기·쓰기를 허용하는지 확인한다. 캐시 거짓통과를 피해 source:.server로 읽는다.
@MainActor
enum RankingSelfTest {
    static func run() async {
        NSLog("RANKTEST: ── 시작 ──")
        let db = Firestore.firestore(database: "mineappdatabase")
        // 실제 랭킹을 더럽히지 않도록 합성 deviceId + 매우 큰 시간(최하위 정렬)을 쓴다.
        let testDevice = "ruletest_" + UUID().uuidString.prefix(8)
        let diff = Difficulty.beginner.rawValue
        let docId = "\(testDevice)_\(diff)"

        // 0) 익명 로그인 보장(규칙: auth != null)
        #if canImport(FirebaseAuth)
        do {
            if Auth.auth().currentUser == nil { _ = try await Auth.auth().signInAnonymously() }
            NSLog("RANKTEST: 익명 로그인 OK (uid=\(Auth.auth().currentUser?.uid ?? "nil"))")
        } catch {
            finish("FAIL — 익명 로그인 실패: \(error). Authentication 익명 사용 ON 확인.")
            return
        }
        #endif

        // 1) 쓰기 — 규칙이 막으면 여기서 throw
        do {
            try await db.collection("scores").document(docId).setData([
                "name": "RULETEST", "difficulty": diff, "timeSec": 99_999,
                "deviceId": testDevice, "createdAt": FieldValue.serverTimestamp()
            ], merge: true)
            NSLog("RANKTEST: ✓ 쓰기 성공 — docId=\(docId)")
        } catch {
            finish("FAIL — scores 쓰기 거부: \(error). 콘솔에 'match /scores/{id} ... write' 규칙 확인.")
            return
        }

        // 2) 서버에서 직접 읽기 — 규칙이 막으면 throw, 통과하면 방금 쓴 문서가 보여야 함
        do {
            let snap = try await db.collection("scores")
                .whereField("difficulty", isEqualTo: diff)
                .limit(to: 300)
                .getDocuments(source: .server)
            let mine = snap.documents.first { $0.documentID == docId }
            if mine != nil {
                NSLog("RANKTEST: ✓ 서버 읽기에서 테스트 문서 확인 — scores 총 \(snap.documents.count)건")
                try? await db.collection("scores").document(docId).delete()   // 정리
                finish("PASS — scores 읽기·쓰기 모두 통과(랭킹 공유 정상). 테스트 문서 정리 완료.")
            } else {
                try? await db.collection("scores").document(docId).delete()
                finish("FAIL — 쓴 문서가 서버 읽기에 없음(예상치 못한 상태).")
            }
        } catch {
            try? await db.collection("scores").document(docId).delete()
            finish("FAIL — scores 읽기 거부: \(error). 콘솔에 'match /scores/{id} ... read' 규칙 확인.")
        }
    }

    private static func finish(_ message: String) {
        NSLog("RANKTEST: 결과 → \(message)")
        NSLog("RANKTEST: ── 종료 ──")
        exit(0)
    }
}

#endif
