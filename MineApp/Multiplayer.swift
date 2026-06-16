import Foundation

/// 대전 승리 규칙
enum RaceRule: String {
    case speed = "speed"   // 같은 보드를 더 빨리 클리어한 사람 승 (기본)
    case score = "score"   // 같은 보드에서 보드가 끝났을 때 지뢰를 더 많이 찾은(깃발) 사람 승 (지뢰 대결)

    var title: String {
        switch self {
        case .speed: return "스피드"
        case .score: return "지뢰 대결"
        }
    }
    var subtitle: String {
        switch self {
        case .speed: return "먼저 다 클리어하면 승"
        case .score: return "보드 끝났을 때 더 많이 찾으면 승"
        }
    }
}

/// 매치 정보 — 서버(또는 목)가 양쪽 플레이어에게 동일하게 전달한다.
/// 같은 seed → 양쪽이 동일한 보드(결정적 생성).
struct MatchInfo {
    let seed: UInt64
    let difficulty: Difficulty
    let safeR: Int
    let safeC: Int
    let opponentName: String
    var rule: RaceRule = .speed
}

/// 레이서(나/상대)의 진행 상태
enum RacerPhase { case playing, won, lost }

/// 상대의 현재 상황
struct OpponentStatus {
    var progress: Double = 0          // 0~1 (스피드=열린 안전칸 비율 / 점수=정답깃발 비율)
    var phase: RacerPhase = .playing
    var elapsed: Int = 0
    var score: Int = 0                // 지뢰 사냥 모드의 순점수(정답깃발 − 오답)
}

/// 레이스 결과
enum RaceResult { case win, lose, draw }

/// 실시간 공유 보드 상태(지뢰 대결). 서버가 보관하는 한 판의 진실을 양쪽에 전달한다.
/// 인덱스 = row * cols + col.
struct SharedBoardState {
    var revealed: [Int] = []          // 열린 안전 칸 (공유)
    var exploded: [Int] = []          // 실수로 열린 지뢰 칸 (공유, 누구 점수도 아님)
    var myFlags: [Int] = []           // 내가 꽂은 깃발 (내 색)
    var oppFlags: [Int] = []          // 상대가 꽂은 깃발 (상대 색)
}

/// 레이스 진입 방식 — 홈에서 고른 모드가 그대로 전달된다.
enum RaceMode: Equatable {
    case quick(Difficulty)             // 자동 대기열 매칭(아무나) — 스피드 고정
    case bot(Difficulty)               // 봇과 레이스(오프라인) — 스피드 고정
    case host(Difficulty, RaceRule)    // 방 만들기 → 코드 발급 (규칙 선택)
    case join(code: String)            // 코드로 참가 (규칙은 방에서 받음)

    var isBot: Bool { if case .bot = self { return true } else { return false } }

    /// 초기 화면 방향 결정용 난이도. 참가는 매칭 전이라 알 수 없어 nil.
    var difficulty: Difficulty? {
        switch self {
        case .quick(let d), .bot(let d), .host(let d, _): return d
        case .join: return nil
        }
    }
}

/// 매칭 중 발생할 수 있는 오류
enum MatchError: LocalizedError {
    case roomNotFound        // 코드에 해당하는 대기 방 없음(없거나 이미 참 / 만료)
    case roomFull            // 방이 이미 다른 상대로 채워짐
    case cancelled           // 사용자가 취소

    var errorDescription: String? {
        switch self {
        case .roomNotFound: return "해당 코드의 방을 찾을 수 없어요"
        case .roomFull:     return "이미 다른 상대가 입장한 방이에요"
        case .cancelled:    return "취소되었습니다"
        }
    }
}

/// 친구 초대용 방 코드 생성기 — 헷갈리는 글자(0·O·1·I·L) 제외한 6자리.
enum RoomCode {
    static let alphabet = Array("ABCDEFGHJKMNPQRSTUVWXYZ23456789")
    static func generate(_ length: Int = 6) -> String {
        String((0..<length).map { _ in alphabet.randomElement()! })
    }
    /// 입력 정규화(대문자/공백 제거)
    static func normalize(_ raw: String) -> String {
        raw.uppercased().filter { alphabet.contains($0) }
    }
}

/// 매치메이킹 + 상대 동기화 추상화.
/// 오프라인에선 목(mock) 구현이, Firebase SDK가 있으면 FirebaseMatchService가 쓰인다.
@MainActor
protocol MatchService: AnyObject {
    /// 상대 상태가 바뀔 때 호출되는 콜백
    var onOpponent: ((OpponentStatus) -> Void)? { get set }
    /// 방 만들기에서 코드가 발급되면 호출되는 콜백(호스트 UI에 코드 표시용)
    var onRoomCode: ((String) -> Void)? { get set }
    /// 실시간 공유 보드(지뢰 대결)가 갱신될 때 호출되는 콜백. 양쪽이 같은 한 판을 본다.
    var onRemoteBoard: ((SharedBoardState) -> Void)? { get set }
    /// 자동 대기열 매칭: 같은 난이도 상대를 찾으면 공유 MatchInfo 반환(스피드 규칙)
    func find(difficulty: Difficulty) async throws -> MatchInfo
    /// 방 만들기(호스트): 코드를 onRoomCode로 알리고, 상대가 입장하면 MatchInfo 반환
    func createRoom(difficulty: Difficulty, rule: RaceRule) async throws -> MatchInfo
    /// 코드로 참가(게스트): 매칭되면 호스트와 동일한 MatchInfo 반환
    func joinRoom(code: String) async throws -> MatchInfo
    /// 매치 시작 후 상대 관찰/시뮬레이션 시작
    func beginRace()
    /// 내 진행률·점수·결과를 상대에게 알림(실제 서버용; 목에선 무시)
    func report(progress: Double, phase: RacerPhase, elapsed: Int, score: Int)
    /// 지뢰 대결(공유 보드): 내가 연 칸들을 공유한다(안전 칸 + 실수로 연 지뢰).
    func pushReveal(_ safe: [Int], exploded: [Int])
    /// 지뢰 대결(공유 보드): 내 깃발을 꽂거나(set=true) 뺀다(set=false).
    func pushFlag(_ index: Int, set: Bool)
    /// 매치 종료/이탈
    func leave()
}

/// 오프라인 테스트용 목 상대 — 봇이 시간에 따라 진행하다 일정 시각에 완료한다.
@MainActor
final class MockMatchService: MatchService {
    var onOpponent: ((OpponentStatus) -> Void)?
    var onRoomCode: ((String) -> Void)?
    var onRemoteBoard: ((SharedBoardState) -> Void)?

    private var timer: Timer?
    private var elapsed = 0
    private let finishAt: Int   // 상대가 완료하는 시각(초)
    private var rule: RaceRule = .speed
    private var mineGoal = 10   // 지뢰 사냥 모드에서 봇이 도달할 정답깃발 수

    init(opponentFinishSeconds: Int = Int.random(in: 18...34)) {
        finishAt = max(3, opponentFinishSeconds)
    }

    func find(difficulty: Difficulty) async throws -> MatchInfo {
        try await Task.sleep(nanoseconds: 1_500_000_000)   // 매칭 연출용 지연
        return mockInfo(difficulty: difficulty, rule: .speed)
    }

    /// 오프라인 빌드 유지용 더미 — 코드를 즉시 발급하고 잠시 뒤 봇이 입장한 척한다.
    func createRoom(difficulty: Difficulty, rule: RaceRule) async throws -> MatchInfo {
        onRoomCode?(RoomCode.generate())
        try await Task.sleep(nanoseconds: 2_000_000_000)
        return mockInfo(difficulty: difficulty, rule: rule)
    }

    /// 오프라인에선 실제 방이 없으므로 어떤 코드든 봇과 매칭(난이도는 중급 기본).
    func joinRoom(code: String) async throws -> MatchInfo {
        try await Task.sleep(nanoseconds: 1_500_000_000)
        return mockInfo(difficulty: .intermediate, rule: .speed)
    }

    private func mockInfo(difficulty: Difficulty, rule: RaceRule) -> MatchInfo {
        self.rule = rule
        // 지뢰 대결: 봇이 만점이면 이길 수 없으니 보드 완료 시 찾는 지뢰를 절반~85% 수준으로.
        self.mineGoal = max(1, Int(Double(difficulty.mineCount) * Double.random(in: 0.5...0.85)))
        return MatchInfo(
            seed: UInt64.random(in: UInt64.min...UInt64.max),
            difficulty: difficulty,
            safeR: difficulty.rows / 2,
            safeC: difficulty.cols / 2,
            opponentName: Self.names.randomElement()!,
            rule: rule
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
        let frac = min(1, Double(elapsed) / Double(finishAt))
        let score = Int((frac * Double(mineGoal)).rounded())
        if elapsed >= finishAt {
            onOpponent?(OpponentStatus(progress: 1, phase: .won, elapsed: elapsed, score: mineGoal))
            timer?.invalidate(); timer = nil
        } else {
            onOpponent?(OpponentStatus(progress: frac, phase: .playing, elapsed: elapsed,
                                       score: rule == .score ? score : 0))
        }
    }

    func report(progress: Double, phase: RacerPhase, elapsed: Int, score: Int) {
        // 목에서는 처리 없음 (실제 서버에선 내 진행/결과를 상대에게 전송)
    }

    // 오프라인 목에는 공유할 실제 상대가 없으므로 동작 동기화는 무시한다.
    func pushReveal(_ safe: [Int], exploded: [Int]) {}
    func pushFlag(_ index: Int, set: Bool) {}

    func leave() { timer?.invalidate(); timer = nil }

    private static let names = ["지뢰왕", "폭탄해체가", "깃발장인", "마인스위퍼", "행운의초보", "스피드러너", "9초컷"]
}
