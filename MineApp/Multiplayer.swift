import Foundation

/// 매치 정보 — 서버(또는 목)가 양쪽 플레이어에게 동일하게 전달한다.
/// 같은 seed → 양쪽이 동일한 보드(결정적 생성).
struct MatchInfo {
    let seed: UInt64
    let difficulty: Difficulty
    let safeR: Int
    let safeC: Int
    let opponentName: String
}

/// 레이서(나/상대)의 진행 상태
enum RacerPhase { case playing, won, lost }

/// 상대의 현재 상황
struct OpponentStatus {
    var progress: Double = 0          // 0~1 (열린 안전 칸 비율)
    var phase: RacerPhase = .playing
    var elapsed: Int = 0
}

/// 레이스 결과
enum RaceResult { case win, lose }

/// 매치메이킹 + 상대 동기화 추상화.
/// 지금은 목(mock) 구현으로 오프라인 동작하고, 이후 FirebaseMatchService로 교체한다.
@MainActor
protocol MatchService: AnyObject {
    /// 상대 상태가 바뀔 때 호출되는 콜백
    var onOpponent: ((OpponentStatus) -> Void)? { get set }
    /// 매칭: 성사되면 공유 MatchInfo 반환
    func find(difficulty: Difficulty) async throws -> MatchInfo
    /// 매치 시작 후 상대 관찰/시뮬레이션 시작
    func beginRace()
    /// 내 진행률·결과를 상대에게 알림(실제 서버용; 목에선 무시)
    func report(progress: Double, phase: RacerPhase, elapsed: Int)
    /// 매치 종료/이탈
    func leave()
}

/// 오프라인 테스트용 목 상대 — 봇이 시간에 따라 진행하다 일정 시각에 완료한다.
@MainActor
final class MockMatchService: MatchService {
    var onOpponent: ((OpponentStatus) -> Void)?

    private var timer: Timer?
    private var elapsed = 0
    private let finishAt: Int   // 상대가 완료하는 시각(초)

    init(opponentFinishSeconds: Int = Int.random(in: 18...34)) {
        finishAt = max(3, opponentFinishSeconds)
    }

    func find(difficulty: Difficulty) async throws -> MatchInfo {
        try await Task.sleep(nanoseconds: 1_500_000_000)   // 매칭 연출용 지연
        return MatchInfo(
            seed: UInt64.random(in: UInt64.min...UInt64.max),
            difficulty: difficulty,
            safeR: difficulty.rows / 2,
            safeC: difficulty.cols / 2,
            opponentName: Self.names.randomElement()!
        )
    }

    func beginRace() {
        elapsed = 0
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.tick() }
        }
    }

    private func tick() {
        elapsed += 1
        if elapsed >= finishAt {
            onOpponent?(OpponentStatus(progress: 1, phase: .won, elapsed: elapsed))
            timer?.invalidate(); timer = nil
        } else {
            onOpponent?(OpponentStatus(progress: Double(elapsed) / Double(finishAt),
                                       phase: .playing, elapsed: elapsed))
        }
    }

    func report(progress: Double, phase: RacerPhase, elapsed: Int) {
        // 목에서는 처리 없음 (실제 서버에선 내 진행/결과를 상대에게 전송)
    }

    func leave() { timer?.invalidate(); timer = nil }

    private static let names = ["지뢰왕", "폭탄해체가", "깃발장인", "마인스위퍼", "행운의초보", "스피드러너", "9초컷"]
}
