import Foundation

/// 대전 승리 규칙
enum RaceRule: String, CaseIterable {
    case speed = "speed"   // 같은 보드를 더 빨리 클리어한 사람 승 (기본)
    case score = "score"   // 같은 보드에서 보드가 끝났을 때 지뢰를 더 많이 찾은(깃발) 사람 승 (지뢰 대결)
    case coop  = "coop"    // 같은 보드를 둘이서 함께 풀어 클리어 (협동). 누구든 지뢰를 밟으면 함께 패배.

    var title: String {
        switch self {
        case .speed: return "스피드"
        case .score: return "지뢰 대결"
        case .coop:  return "합동"
        }
    }
    var subtitle: String {
        switch self {
        case .speed: return "먼저 다 클리어하면 승"
        case .score: return "보드 끝났을 때 더 많이 찾으면 승"
        case .coop:  return "둘이서 함께 모두 클리어"
        }
    }

    /// 한 보드를 실시간으로 공유하는 규칙인지(지뢰 대결·합동). 스피드는 같은 보드를 각자 푼다.
    var sharesBoard: Bool { self == .score || self == .coop }

    /// 이 규칙에서 고를 수 있는 난이도.
    /// 합동(협동)은 좁은 보드에선 함께 푸는 묘미가 적어 고급·최고급만 허용한다.
    var allowedDifficulties: [Difficulty] {
        self == .coop ? [.expert, .ultimate] : Difficulty.allCases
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
    var isHost = false      // 내가 방을 만든 쪽인지(보물찾기: 호스트=좌상단, 게스트=우하단 출발)
    var opponentTitle: String = ""   // 상대가 장착한 칭호(닉네임 밑 배지). 없으면 "".

    /// 봇/목 상대에게 붙일 임의 칭호(연출용). 일부는 미착용("")으로 둔다. 이름은 카탈로그(Title.all)에 있어 색이 복원된다.
    static func randomBotTitle() -> String {
        ["지뢰 입문자", "초급 졸업", "중급 사냥꾼", "스피드러너", "대전 새내기",
         "연승가도", "황금손", "수집가", "", ""].randomElement()!
    }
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
    case quick(Difficulty, RaceRule)   // 자동 대기열 매칭(아무나) — 규칙 선택(스피드 / 지뢰 대결)
    case bot(Difficulty, RaceRule)     // 봇과 대전(오프라인) — 규칙 선택(스피드 / 지뢰 대결)
    case host(Difficulty, RaceRule)    // 방 만들기 → 코드 발급 (규칙 선택)
    case join(code: String)            // 코드로 참가 (규칙은 방에서 받음)

    var isBot: Bool { if case .bot = self { return true } else { return false } }

    /// 초기 화면 방향 결정용 난이도. 참가는 매칭 전이라 알 수 없어 nil.
    var difficulty: Difficulty? {
        switch self {
        case .quick(let d, _), .bot(let d, _), .host(let d, _): return d
        case .join: return nil
        }
    }
}

/// 매칭 중 발생할 수 있는 오류
enum MatchError: LocalizedError {
    case roomNotFound        // 코드에 해당하는 대기 방 없음(없거나 이미 참 / 만료)
    case roomFull            // 방이 이미 다른 상대로 채워짐
    case cancelled           // 사용자가 취소
    case opponentLeft        // 재대결 대기 중 상대가 나감(같은 상대와 다시 할 수 없음)
    case noOpponent          // 자동 매칭에서 제한 시간 내 상대를 찾지 못함(무한 로딩 방지)

    var errorDescription: String? {
        switch self {
        case .roomNotFound: return "해당 코드의 방을 찾을 수 없어요"
        case .roomFull:     return "이미 다른 상대가 입장한 방이에요"
        case .cancelled:    return "취소되었습니다"
        case .opponentLeft: return "상대가 게임에서 나갔어요"
        case .noOpponent:   return "상대를 찾지 못했어요. 잠시 후 다시 시도해 주세요"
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
    /// 상대가 매치에서 나갔을 때 호출(부전승 처리용). 패배(지뢰 밟음)와는 구분된다.
    var onOpponentLeft: (() -> Void)? { get set }
    /// 협동("너에게 닿기를"): 파트너가 확성기에 도달했을 때 그 위치(셀 인덱스)를 받는다.
    var onPing: ((Int) -> Void)? { get set }
    /// 협동: 파트너가 지뢰를 밟았을 때 호출 — 내 깃발 1개를 무작위로 떨어뜨린다.
    var onFlagPenalty: (() -> Void)? { get set }
    /// 자동 대기열 매칭: 같은 난이도·규칙 상대를 찾으면 공유 MatchInfo 반환
    func find(difficulty: Difficulty, rule: RaceRule) async throws -> MatchInfo
    /// 방 만들기(호스트): 코드를 onRoomCode로 알리고, 상대가 입장하면 MatchInfo 반환
    func createRoom(difficulty: Difficulty, rule: RaceRule) async throws -> MatchInfo
    /// 코드로 참가(게스트): 매칭되면 호스트와 동일한 MatchInfo 반환
    func joinRoom(code: String) async throws -> MatchInfo
    /// 같은 상대와 한 판 더(다시하기). 양쪽이 모두 호출하면 같은 매치에서 새 보드로 재시작한다.
    /// 상대가 나가거나(부전승 화면에서 나가기) 취소되면 throw 한다.
    func rematch() async throws -> MatchInfo
    /// 매치 시작 후 상대 관찰/시뮬레이션 시작
    func beginRace()
    /// 내 진행률·점수·결과를 상대에게 알림(실제 서버용; 목에선 무시)
    func report(progress: Double, phase: RacerPhase, elapsed: Int, score: Int)
    /// 지뢰 대결(공유 보드): 내가 연 칸들을 공유한다(안전 칸 + 실수로 연 지뢰).
    func pushReveal(_ safe: [Int], exploded: [Int])
    /// 지뢰 대결(공유 보드): 내 깃발을 꽂거나(set=true) 뺀다(set=false).
    func pushFlag(_ index: Int, set: Bool)
    /// 협동("너에게 닿기를"): 내가 도달한 확성기 위치(셀 인덱스)를 파트너에게 알린다.
    func pushPing(_ index: Int)
    /// 협동: 내가 지뢰를 밟았으니 파트너의 깃발 1개를 떨어뜨리라고 알린다.
    func pushFlagPenalty()
    /// 매치 종료/이탈
    func leave()
}

/// 확성기 핑·깃발 페널티는 협동 모드에서만 쓰여 오프라인(목/봇) 서비스엔 기본 무동작을 준다.
extension MatchService {
    func pushPing(_ index: Int) {}
    func pushFlagPenalty() {}
}

/// 오프라인 테스트용 목 상대 — 봇이 시간에 따라 진행하다 일정 시각에 완료한다.
@MainActor
final class MockMatchService: MatchService {
    var onOpponent: ((OpponentStatus) -> Void)?
    var onRoomCode: ((String) -> Void)?
    var onRemoteBoard: ((SharedBoardState) -> Void)?
    var onOpponentLeft: (() -> Void)?   // 목 상대는 나가지 않으므로 호출되지 않음
    var onPing: ((Int) -> Void)?
    var onFlagPenalty: (() -> Void)?

    private var timer: Timer?
    private var elapsed = 0
    private let finishAt: Int   // 상대가 완료하는 시각(초)
    private var rule: RaceRule = .speed
    private var lastDifficulty: Difficulty = .intermediate   // 재대결 시 같은 난이도 재사용
    private var mineGoal = 10   // 지뢰 사냥 모드에서 봇이 도달할 정답깃발 수

    init(opponentFinishSeconds: Int = Int.random(in: 27...45)) {
        finishAt = max(3, opponentFinishSeconds)
    }

    func find(difficulty: Difficulty, rule: RaceRule) async throws -> MatchInfo {
        try await Task.sleep(nanoseconds: 1_500_000_000)   // 매칭 연출용 지연
        return mockInfo(difficulty: difficulty, rule: rule)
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

    /// 오프라인에는 실제 상대가 없으므로 같은 난이도·규칙으로 새 판을 연다(연출용 지연 포함).
    func rematch() async throws -> MatchInfo {
        try await Task.sleep(nanoseconds: 1_000_000_000)
        return mockInfo(difficulty: lastDifficulty, rule: rule)
    }

    private func mockInfo(difficulty: Difficulty, rule: RaceRule) -> MatchInfo {
        self.rule = rule
        self.lastDifficulty = difficulty
        // 지뢰 대결: 봇이 만점이면 이길 수 없으니 보드 완료 시 찾는 지뢰를 절반~85% 수준으로.
        self.mineGoal = max(1, Int(Double(difficulty.mineCount) * Double.random(in: 0.5...0.85)))
        return MatchInfo(
            seed: UInt64.random(in: UInt64.min...UInt64.max),
            difficulty: difficulty,
            safeR: difficulty.rows / 2,
            safeC: difficulty.cols / 2,
            opponentName: Self.names.randomElement()!,
            rule: rule,
            opponentTitle: MatchInfo.randomBotTitle()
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

/// 봇전 전용 서비스 — 오프라인에서 봇과 대결한다.
/// - 스피드: 시간 기반으로 상대 진행을 시뮬레이션하다 일정 시각에 완료한다.
/// - 지뢰 대결: 봇이 같은 보드의 '미러'를 직접 플레이한다. 봇이 지뢰를 차지(깃발)하거나 안전 칸을
///   열면 onRemoteBoard로 사람 화면의 공유 보드에 반영되고, 사람의 동작은 pushReveal/pushFlag로
///   봇 미러에 반영된다. 양쪽이 같은 한 판에서 지뢰를 두고 실시간으로 겨룬다.
@MainActor
final class BotMatchService: MatchService {
    var onOpponent: ((OpponentStatus) -> Void)?
    var onRoomCode: ((String) -> Void)?
    var onRemoteBoard: ((SharedBoardState) -> Void)?
    var onOpponentLeft: (() -> Void)?   // 봇은 나가지 않으므로 호출되지 않음
    var onPing: ((Int) -> Void)?
    var onFlagPenalty: (() -> Void)?

    private let rule: RaceRule
    private var info: MatchInfo?

    // 스피드: 시간 기반 상대 시뮬레이션
    private var speedTimer: Timer?
    private var elapsed = 0
    private var finishAt: Int           // 실제 완료 시각(초) — find(difficulty:)에서 난이도에 맞게 정해진다
    private let finishOverride: Int?    // 명시적으로 지정한 완료 시각(테스트용). 있으면 난이도 기본값보다 우선.

    // 지뢰 대결: 봇이 직접 플레이하는 공유 보드 미러
    private var botModel: GameModel?
    private var botTask: Task<Void, Never>?
    private var humanFlags: Set<Int> = []
    private var flagBias = 0.45         // 한 수에서 (추론된)지뢰를 차지할 확률 — 낮을수록 숫자를 더 연다

    private static let neighbors = [(-1,-1),(-1,0),(-1,1),(0,-1),(0,1),(1,-1),(1,0),(1,1)]

    init(rule: RaceRule, opponentFinishSeconds: Int? = nil) {
        self.rule = rule
        self.finishOverride = opponentFinishSeconds.map { max(5, $0) }
        // 난이도가 정해지는 find(difficulty:)에서 다시 설정. 그 전까지의 임시 기본값.
        self.finishAt = finishOverride ?? 60
    }

    // MARK: 매칭(봇은 즉시 성사)

    func find(difficulty: Difficulty, rule: RaceRule) async throws -> MatchInfo {
        try await Task.sleep(nanoseconds: 1_200_000_000)   // 매칭 연출용 지연
        // 봇의 규칙은 생성 시 고정(self.rule)이라 인자 rule은 무시한다.
        let info = MatchInfo(
            seed: UInt64.random(in: UInt64.min...UInt64.max),
            difficulty: difficulty,
            safeR: difficulty.rows / 2,
            safeC: difficulty.cols / 2,
            opponentName: Self.names.randomElement()!,
            rule: self.rule,
            opponentTitle: MatchInfo.randomBotTitle()
        )
        self.info = info
        // 스피드 모드: 난이도가 높을수록 봇이 늦게 완료해 사람이 이길 여유를 준다.
        self.finishAt = finishOverride ?? Self.speedFinishSeconds(for: difficulty)
        return info
    }

    // 봇전엔 방 코드/참가 개념이 없다(자동 매칭과 동일하게 처리).
    func createRoom(difficulty: Difficulty, rule: RaceRule) async throws -> MatchInfo {
        try await find(difficulty: difficulty, rule: rule)
    }
    func joinRoom(code: String) async throws -> MatchInfo {
        try await find(difficulty: .intermediate, rule: rule)
    }
    // 같은 봇과 한 판 더 — 직전 난이도로 새 보드를 연다.
    func rematch() async throws -> MatchInfo {
        try await find(difficulty: info?.difficulty ?? .intermediate, rule: rule)
    }

    func beginRace() {
        guard let info else { return }
        switch rule {
        case .speed: startSpeedSim()
        case .score: startBoardBot(info)
        case .coop:  startCoopBot(info)
        }
    }

    func report(progress: Double, phase: RacerPhase, elapsed: Int, score: Int) {
        // 봇은 사람 진행을 공유 보드로 직접 보므로 별도 처리 없음.
    }

    // 사람의 공유 보드 동작을 봇 미러에 반영한다(지뢰 대결: 차지된 칸 회피 / 합동: 함께 패배·승리 판정).
    func pushReveal(_ safe: [Int], exploded: [Int]) {
        guard rule.sharesBoard, let model = botModel else { return }
        model.applySharedState(SharedBoardState(revealed: safe, exploded: exploded,
                                                myFlags: [], oppFlags: Array(humanFlags)))
    }
    func pushFlag(_ index: Int, set: Bool) {
        guard rule.sharesBoard, let model = botModel else { return }
        if set {
            humanFlags.insert(index)
        } else {
            humanFlags.remove(index)
            // 합동: 사람이 파트너(봇)가 꽂은 깃발을 치웠다면 봇 미러에서도 내린다(깃발이 되살아나지 않게).
            if rule == .coop {
                let r = index / model.cols, c = index % model.cols
                if model.grid[r][c].isFlagged && model.grid[r][c].flagOwner == .me {
                    model.toggleFlag(r, c)
                }
            }
        }
        model.applySharedState(SharedBoardState(revealed: [], exploded: [],
                                                myFlags: [], oppFlags: Array(humanFlags)))
    }

    func leave() {
        speedTimer?.invalidate(); speedTimer = nil
        botTask?.cancel(); botTask = nil
        // botModel은 다음 대결(재매칭) 때 재사용 — startSeededGame이 타이머를 정리/재시작한다.
    }

    // MARK: 스피드 — 시간 기반 상대

    private func startSpeedSim() {
        elapsed = 0
        speedTimer?.invalidate()
        speedTimer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.speedTick() }
        }
    }
    private func speedTick() {
        elapsed += 1
        if elapsed >= finishAt {
            onOpponent?(OpponentStatus(progress: 1, phase: .won, elapsed: elapsed, score: 0))
            speedTimer?.invalidate(); speedTimer = nil
        } else {
            onOpponent?(OpponentStatus(progress: min(1, Double(elapsed) / Double(finishAt)),
                                       phase: .playing, elapsed: elapsed, score: 0))
        }
    }

    // MARK: 지뢰 대결 — 봇이 같은 보드를 직접 플레이

    private func startBoardBot(_ info: MatchInfo) {
        let model = botModel ?? GameModel()
        model.difficulty = info.difficulty
        model.startSeededGame(seed: info.seed, safeR: info.safeR, safeC: info.safeC,
                              rule: .score, shared: true)
        // 봇이 연 칸/꽂은 깃발을 사람 화면(공유 보드)으로 내보낸다.
        model.onPushReveal = { [weak self] _, _ in self?.emitBoard() }
        model.onPushFlag   = { [weak self] _, _ in self?.emitBoard() }
        botModel = model
        humanFlags.removeAll()
        flagBias = Self.flagBias(for: info.difficulty)
        scheduleBotMoves(info.difficulty)
    }

    private func scheduleBotMoves(_ difficulty: Difficulty) {
        let base = Self.turnInterval(for: difficulty)
        botTask?.cancel()
        botTask = Task { @MainActor [weak self] in
            // 사람이 먼저 보드를 살펴볼 여유를 준다(시작하자마자 점수가 벌어지는 느낌 방지).
            try? await Task.sleep(nanoseconds: 2_200_000_000)
            while !Task.isCancelled {
                guard let self, let model = self.botModel, model.state == .playing else { return }
                self.botActOnce(on: model)
                // 후반으로 갈수록 봇이 느려지도록 진행도 기반 배율을 곱한다(초반 빠름·후반 완화).
                let pace = Self.paceMultiplier(self.botProgress(of: model))
                let jitter = Double.random(in: 0.75...1.6)
                try? await Task.sleep(nanoseconds: UInt64(base * pace * jitter * 1_000_000_000))
            }
        }
    }

    // MARK: 합동(협동) — 봇이 같은 보드를 함께 푼다

    /// 봇 파트너가 같은 한 판을 함께 푼다. 봇이 연 칸/꽂은 깃발은 사람 화면(공유 보드)에 반영되고,
    /// 사람의 동작은 pushReveal/pushFlag로 봇 미러에 반영된다. 누구든 지뢰를 밟으면 양쪽 모델이
    /// 함께 .lost가 되고, 모든 안전 칸을 열면 함께 .won이 된다(승패는 각자 보드에서 직접 판정).
    private func startCoopBot(_ info: MatchInfo) {
        let model = botModel ?? GameModel()
        model.difficulty = info.difficulty
        model.startSeededGame(seed: info.seed, safeR: info.safeR, safeC: info.safeC,
                              rule: .coop, shared: true)
        model.onPushReveal = { [weak self] _, _ in self?.emitBoard() }
        model.onPushFlag   = { [weak self] _, _ in self?.emitBoard() }
        botModel = model
        humanFlags.removeAll()
        scheduleCoopMoves(info.difficulty)
    }

    private func scheduleCoopMoves(_ difficulty: Difficulty) {
        let base = Self.turnInterval(for: difficulty)
        botTask?.cancel()
        botTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 2_200_000_000)   // 사람이 먼저 시작할 여유
            while !Task.isCancelled {
                guard let self, let model = self.botModel, model.state == .playing else { return }
                self.botActOnceCoop(on: model)
                let jitter = Double.random(in: 0.75...1.6)
                try? await Task.sleep(nanoseconds: UInt64(base * jitter * 1_000_000_000))
            }
        }
    }

    /// 합동 봇 한 수 — '확정된' 안전 칸만 연다. 확정 지뢰엔 깃발을 꽂아 사람이 피하도록 표시한다.
    /// 추측은 하지 않는다(추측이 빗나가면 둘 다 패배하므로). 막히면 사람이 결정할 때까지 기다린다.
    private func botActOnceCoop(on model: GameModel) {
        let d = deductions(in: model)
        if let safe = d.safe.first(where: {
            !model.grid[$0.0][$0.1].isRevealed && !model.grid[$0.0][$0.1].isFlagged
        }) {
            model.reveal(safe.0, safe.1)                // 확실히 안전한 칸만 연다
        } else if let mine = d.mines.first(where: {
            !model.grid[$0.0][$0.1].isFlagged && model.grid[$0.0][$0.1].flagOwner == nil
        }) {
            claim(mine, on: model)                      // 확정 지뢰 표시(함께 피하기용)
        }
        // 확정 추론이 없으면 대기 — 위험한 추측은 사람에게 맡긴다.
    }

    /// 봇 한 수 — 사람처럼 둔다.
    /// 1) 열린 숫자만으로 안전/지뢰를 추론한다. 2) 숫자를 열어 정보를 모으는 걸 우선시하되,
    /// 확정된 지뢰는 (flagBias 확률로) 깃발을 꽂아 차지한다. 3) 추론이 막히면 보드를 넓힌다.
    private func botActOnce(on model: GameModel) {
        let d = deductions(in: model)

        // 확정 지뢰가 있으면 일부만 차지하고, 나머지 턴엔 숫자를 더 연다(사람처럼 천천히).
        if !d.mines.isEmpty, Double.random(in: 0...1) < flagBias {
            claim(d.mines.randomElement()!, on: model)
        } else if let safe = d.safe.randomElement() {
            model.reveal(safe.0, safe.1)            // 추론으로 안전한 칸을 연다(숫자 확장)
        } else if !d.mines.isEmpty {
            claim(d.mines.randomElement()!, on: model)
        } else if let safe = frontierSafeCell(in: model) {
            model.reveal(safe.0, safe.1)            // 추론이 막힘 → 안전한 칸을 골라 보드를 넓힌다
        } else if let mine = unclaimedMine(in: model) {
            claim(mine, on: model)                  // 최후의 수단(교착 방지)
        }
    }

    private func claim(_ cell: (Int, Int), on model: GameModel) {
        // 이미 (사람이) 차지/오픈된 칸이면 건너뛴다.
        guard !model.grid[cell.0][cell.1].isRevealed, !model.grid[cell.0][cell.1].isFlagged else { return }
        model.toggleFlag(cell.0, cell.1)            // 깃발 = 지뢰 차지(점수)
    }

    /// 열린 숫자만으로 확정할 수 있는 안전 칸/지뢰 칸(사람의 기본 추론과 동일).
    /// - 숫자 == 주변 확정지뢰(깃발+터진 지뢰) → 나머지 닫힌 칸은 모두 안전
    /// - 숫자 − 확정지뢰 == 닫힌 칸 수 → 닫힌 칸은 모두 지뢰
    private func deductions(in model: GameModel) -> (safe: [(Int, Int)], mines: [(Int, Int)]) {
        let cols = model.cols
        var safe = Set<Int>(), mines = Set<Int>()
        for r in 0..<model.rows {
            for c in 0..<cols {
                let cell = model.grid[r][c]
                guard cell.isRevealed, !cell.isMine, cell.adjacent > 0 else { continue }
                var hidden: [Int] = []
                var known = 0
                for (dr, dc) in Self.neighbors {
                    let nr = r + dr, nc = c + dc
                    guard nr >= 0, nr < model.rows, nc >= 0, nc < cols else { continue }
                    let n = model.grid[nr][nc]
                    if n.isFlagged || n.exploded { known += 1 }      // 깃발/터진 지뢰 = 확정 지뢰
                    else if !n.isRevealed { hidden.append(nr * cols + nc) }
                }
                guard !hidden.isEmpty else { continue }
                if cell.adjacent == known {
                    hidden.forEach { safe.insert($0) }               // 숫자 충족 → 나머지는 안전
                } else if cell.adjacent - known == hidden.count {
                    hidden.forEach { mines.insert($0) }              // 남은 닫힌 칸이 전부 지뢰
                }
            }
        }
        let mineList = mines.subtracting(safe).map { ($0 / cols, $0 % cols) }
        return (safe.map { ($0 / cols, $0 % cols) }, mineList)
    }

    /// 봇 미러의 현재 상태를 사람 화면으로 보낸다(봇 깃발은 상대 색으로 보인다).
    private func emitBoard() {
        guard let model = botModel else { return }
        var s = SharedBoardState()
        var openedSafe = 0
        for r in 0..<model.rows {
            for c in 0..<model.cols {
                let cell = model.grid[r][c]
                let idx = r * model.cols + c
                if cell.isRevealed {
                    if cell.exploded { s.exploded.append(idx) }
                    else { s.revealed.append(idx); openedSafe += 1 }
                } else if cell.isFlagged, cell.flagOwner == .me {
                    s.oppFlags.append(idx)          // 봇 깃발 = 사람 화면에선 상대 색
                }
            }
        }
        onRemoteBoard?(s)
        // 진행바용 — 봇이 연 안전 칸 비율(공유 보드라 사람과 비슷하게 움직인다).
        let total = model.rows * model.cols - model.difficulty.mineCount
        let progress = total > 0 ? min(1, Double(openedSafe) / Double(total)) : 0
        onOpponent?(OpponentStatus(progress: progress, phase: .playing,
                                   elapsed: model.elapsed, score: model.myDuelScore))
    }

    // MARK: 봇 보조 — 후보 칸 찾기

    /// 아직 누구도 차지하지 않은 지뢰. 사람처럼 '열린 칸에 인접한' 지뢰를 먼저, 없으면 아무 지뢰.
    private func unclaimedMine(in model: GameModel) -> (Int, Int)? {
        var frontier: [(Int, Int)] = []
        var any: [(Int, Int)] = []
        for r in 0..<model.rows {
            for c in 0..<model.cols {
                let cell = model.grid[r][c]
                guard cell.isMine, !cell.isRevealed, !cell.isFlagged, cell.flagOwner == nil else { continue }
                any.append((r, c))
                if hasRevealedNeighbor(model, r, c) { frontier.append((r, c)) }
            }
        }
        return frontier.randomElement() ?? any.randomElement()
    }

    /// 열린 칸에 인접한, 아직 닫힌 안전 칸(보드를 자연스럽게 넓혀 준다).
    private func frontierSafeCell(in model: GameModel) -> (Int, Int)? {
        var cands: [(Int, Int)] = []
        for r in 0..<model.rows {
            for c in 0..<model.cols {
                let cell = model.grid[r][c]
                guard !cell.isRevealed, !cell.isMine, !cell.isFlagged else { continue }
                if hasRevealedNeighbor(model, r, c) { cands.append((r, c)) }
            }
        }
        return cands.randomElement()
    }

    private func hasRevealedNeighbor(_ model: GameModel, _ r: Int, _ c: Int) -> Bool {
        for (dr, dc) in Self.neighbors {
            let nr = r + dr, nc = c + dc
            if nr >= 0, nr < model.rows, nc >= 0, nc < model.cols, model.grid[nr][nc].isRevealed {
                return true
            }
        }
        return false
    }

    /// 스피드 모드에서 봇이 보드를 완료하는 목표 시각(초). 난이도가 높을수록 길어 사람이 이길 여유를 준다.
    /// 사용자 요청: 초급은 그대로(짧게), 중급 ≈1분, 고급 ≈5분, 최고급 ≈10분. ±는 매번 살짝 달라지게 둔 것.
    private static func speedFinishSeconds(for d: Difficulty) -> Int {
        switch d {
        case .beginner:     return Int.random(in: 27...43)      // ≈35초 (여유 있게, 편차 크게)
        case .intermediate: return Int.random(in: 80...120)     // ≈1분40초
        case .expert:       return Int.random(in: 360...480)    // ≈7분
        case .ultimate:     return Int.random(in: 720...1000)   // ≈14분
        }
    }

    /// 난이도별 봇의 한 수 간격(초). 클수록 봇이 느리고(약하고), 사람이 이기기 쉽다.
    private static func turnInterval(for d: Difficulty) -> Double {
        switch d {
        case .beginner:     return 2.6
        case .intermediate: return 1.9
        case .expert:       return 1.5
        case .ultimate:     return 1.3
        }
    }

    /// 진행도(0~1)에 따른 봇 속도 배율. 초반은 빠르게(≈1.0배), 후반으로 갈수록 느려진다(최대 ≈2.3배).
    /// 사람은 후반에 판단이 어려워 자연히 느려지는데 봇만 일정하게 빠르면 "정직하게 빠른" 느낌이 들어
    /// 너무 어렵게 느껴진다. 그래서 곡선(progress^1.6)을 줘 초반 속도감은 유지하되 후반을 크게 완화한다.
    private static func paceMultiplier(_ progress: Double) -> Double {
        let p = min(1, max(0, progress))
        return 1.0 + 1.3 * pow(p, 1.6)
    }

    /// 봇이 연 안전 칸 비율(0~1) — 한 수 간격을 후반에 늘리는 데 쓴다.
    private func botProgress(of model: GameModel) -> Double {
        let total = model.rows * model.cols - model.difficulty.mineCount
        guard total > 0 else { return 0 }
        var opened = 0
        for row in model.grid {
            for cell in row where cell.isRevealed && !cell.isMine { opened += 1 }
        }
        return min(1, Double(opened) / Double(total))
    }

    /// 난이도별 '확정 지뢰를 바로 차지할' 확률. 낮을수록 숫자를 더 열고(차지를 덜 하고) 약해진다.
    private static func flagBias(for d: Difficulty) -> Double {
        switch d {
        case .beginner:     return 0.35
        case .intermediate: return 0.45
        case .expert:       return 0.50
        case .ultimate:     return 0.55
        }
    }

    private static let names = ["스윕봇", "마인봇", "지뢰봇", "디텍터봇", "클리어봇", "비프봇"]
}
