import SwiftUI
import Combine

/// 시드 기반 결정적 난수 생성기 — 멀티(레이스)에서 양쪽이 동일한 보드를 생성하기 위함. SplitMix64.
struct SeededGenerator: RandomNumberGenerator {
    private var state: UInt64
    init(seed: UInt64) { state = (seed == 0) ? 0x9E3779B97F4A7C15 : seed }
    mutating func next() -> UInt64 {
        state &+= 0x9E3779B97F4A7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
        z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
        return z ^ (z >> 31)
    }
}

/// 난이도 정의 (클래식 지뢰찾기 기준)
enum Difficulty: String, CaseIterable, Identifiable {
    case beginner = "초급"
    case intermediate = "중급"
    case expert = "고급"
    case ultimate = "최고급"

    var id: String { rawValue }

    var rows: Int {
        switch self {
        case .beginner: return 9
        case .intermediate: return 16
        case .expert: return 30      // 세로로 긴 형태 (폰 화면에 맞춤)
        case .ultimate: return 40    // 세로로 긴 초대형 (세로 화면용)
        }
    }

    var cols: Int {
        switch self {
        case .beginner: return 9
        case .intermediate: return 16
        case .expert: return 16
        case .ultimate: return 20
        }
    }

    var mineCount: Int {
        switch self {
        case .beginner: return 10
        case .intermediate: return 40
        case .expert: return 99
        case .ultimate: return 190
        }
    }

    /// 레이더(아이템) 한 판 사용 상한 — 난이도가 높을수록 더 많이 쓸 수 있다.
    /// 보유 인벤토리가 더 많아도 새 판 티켓은 이 수까지만 채운다.
    var radarCap: Int {
        switch self {
        case .beginner: return 1
        case .intermediate: return 1
        case .expert: return 2
        case .ultimate: return 3
        }
    }

    /// 초대형 판이라 세로를 기본으로 하되 가로 회전도 허용하는 난이도
    var prefersLandscape: Bool { self == .ultimate }

    /// 판 코드의 접두 글자 (대전 코드 인코딩용)
    var code: Character {
        switch self {
        case .beginner: return "B"
        case .intermediate: return "I"
        case .expert: return "E"
        case .ultimate: return "U"
        }
    }

    init?(code: Character) {
        switch code {
        case "B", "b": self = .beginner
        case "I", "i": self = .intermediate
        case "E", "e": self = .expert
        case "U", "u": self = .ultimate
        default: return nil
        }
    }
}

/// 깃발 소유자 — 지뢰 대결(공유 보드)에서 누가 꽂았는지 색으로 구분한다.
enum FlagOwner { case me, opponent }

/// 한 칸의 상태
struct Cell: Identifiable {
    let id: Int
    var isMine = false
    var isRevealed = false
    var isFlagged = false
    var exploded = false        // 밟아서 터진 지뢰
    var adjacent = 0            // 주변 지뢰 수
    var flagOwner: FlagOwner?   // 공유 보드에서 이 깃발을 꽂은 사람(없으면 솔로/스피드)
    var isGolden = false        // 황금지뢰 — 솔로·대전 보드에 자연 배치, 깃발로 발견하면 코인 보상
}

/// 게임 진행 상태
enum GameState {
    case ready    // 첫 클릭 전
    case playing
    case won
    case lost
}

@MainActor
final class GameModel: ObservableObject {

    @Published private(set) var grid: [[Cell]] = []
    @Published private(set) var state: GameState = .ready
    @Published private(set) var elapsed: Int = 0
    @Published var difficulty: Difficulty = .beginner {
        didSet {
            guard !isReconfiguring, difficulty != oldValue else { return }
            newGame()   // 난이도를 바꾸면 그 난이도의 새 판을 만든다.
        }
    }

    /// 현재 판의 시드. 모든 판은 시드로 결정적으로 생성되어 코드로 공유할 수 있다.
    private(set) var seed: UInt64?

    private var isReconfiguring = false   // 내부에서 difficulty를 바꿀 때 didSet 재진입 방지
    private var minesPlaced = false       // 지뢰가 이미 배치됐는지. 솔로는 첫 클릭 때 배치(첫 클릭 안전)
    private var isSolo = true              // 솔로 게임 여부 — 랭킹은 솔로 클리어만 기록(레이스 제외)
    private var timer: Timer?
    private let offsets = [(-1,-1),(-1,0),(-1,1),(0,-1),(0,1),(1,-1),(1,0),(1,1)]

    var rows: Int { difficulty.rows }
    var cols: Int { difficulty.cols }

    /// 대전 승리 규칙 (기본 스피드 = 기존 동작). 지뢰 대결 모드에서만 점수 로직이 켜진다.
    var rule: RaceRule = .speed

    /// 지뢰 대결(온라인): 한 보드를 실시간 공유한다. 켜지면 열기/깃발이 상대와 동기화된다.
    var shared = false

    /// 공유 보드 동작을 서버로 내보내는 훅 (RaceViewModel이 연결).
    var onPushReveal: ((_ safe: [Int], _ exploded: [Int]) -> Void)?   // 내가 연 칸들
    var onPushFlag: ((_ index: Int, _ set: Bool) -> Void)?            // 내 깃발 on/off

    /// 로컬 사용자의 조작(열기/깃발) 시 호출 — 레이스의 자리비움(AFK) 타이머 리셋용.
    /// 상대 동기화(applySharedState)는 이 콜백을 호출하지 않으므로 "내 조작"만 잡힌다.
    var onLocalAction: (() -> Void)?

    /// 솔로 스피드 클리어 시 호출 — 랭킹 기록용 (난이도, 클리어 시간 초). 레이스에서는 호출되지 않는다.
    /// 솔로 클리어 시 호출 — (난이도, 걸린 시간, 이번 판에 아이템을 하나도 안 썼는지).
    var onSoloWin: ((Difficulty, Int, Bool) -> Void)?

    /// 황금지뢰를 처음 깃발로 발견했을 때 호출 — 코인 보상용. 솔로·대전 모두에서 발생한다.
    var onGoldenMineFound: (() -> Void)?

    /// 새 판 시작 시 자동깃발 보유 수를 가져온다(상점 인벤토리 연결). 플레이어 게임만 주입,
    /// 봇은 기본 0(봇은 자동깃발을 쓰지 않는다).
    var autoFlagSupplier: () -> Int = { 0 }
    /// 자동깃발 1개를 실제로 썼을 때 호출 — 상점 인벤토리에서 영구 차감용.
    var onConsumeAutoFlag: (() -> Void)?

    /// 새 판 시작 시 레이더 보유 수를 가져온다(상점 인벤토리 연결). 플레이어 게임만 주입, 봇은 기본 0.
    var radarSupplier: () -> Int = { 0 }
    /// 레이더 1개를 실제로 썼을 때 호출 — 상점 인벤토리에서 영구 차감용.
    var onConsumeRadar: (() -> Void)?

    /// 이미 보상을 준 황금지뢰 칸(인덱스). 깃발을 껐다 켜도 중복 보상되지 않게 한다. 새 판마다 비운다.
    private var goldenAwarded: Set<Int> = []

    /// 솔로 스피드 클리어 결과(클리어 팝업 트리거용). 새 판을 시작하면 nil로 초기화된다.
    /// 기록되는 클리어(이어하기 안 한 솔로)에서만 채워진다 — 레이스/이어한 판에서는 nil.
    @Published var soloWinResult: SoloWinResult?

    struct SoloWinResult: Equatable {
        let difficulty: Difficulty
        let timeSec: Int
        let isBest: Bool       // 이번 클리어가 내 개인 신기록인지
    }

    /// 자동깃발(아이템) 남은 개수 — 솔로 전용, 새 판마다 난이도별로 리셋된다.
    @Published private(set) var autoFlagTickets: Int = 0

    /// 레이더(아이템) 남은 개수 — 새 판마다 난이도별 상한(`Difficulty.radarCap`)까지 채운다.
    @Published private(set) var radarTickets: Int = 0

    /// 이번 판에서 자동깃발(아이템)을 한 번이라도 썼는지 — 솔로 '무아이템 클리어' 칭호 판정용. 새 판마다 리셋된다.
    private(set) var usedAutoFlagThisGame = false

    /// 솔로(기본) 모드 전용 자동깃발 한 판 상한 — 난이도가 높을수록 더 많이 쓸 수 있다.
    /// 다른 모드(대전·협동·보물찾기)는 이 상한이 아니라 `GachaItem.flag.perGameCap`(고정 3)을 쓴다.
    static func soloAutoFlagCap(_ d: Difficulty) -> Int {
        switch d {
        case .beginner:     return 3
        case .intermediate: return 3
        case .expert:       return 5
        case .ultimate:     return 7
        }
    }

    // 한 동작에서 새로 열린 칸을 모아 한 번에 내보내기 위한 버퍼
    private var pendingSafe: [Int] = []
    private var pendingExploded: [Int] = []

    // 이어하기(솔로 스피드 전용): 죽었을 때 되돌리기 위한 기록
    private var gameOverRevealed: [Int] = []   // 게임오버가 자동으로 드러낸 지뢰들 (이어하면 다시 가린다)
    private var reviveExploded: [Int] = []     // 내가 밟아 터뜨린 지뢰 (이어하면 깃발로 표시)
    private var didContinue = false            // 이어하기를 쓴 판인지 — 쓰면 기록/랭킹에 남기지 않는다

    /// 패배 후 이어하기 가능 여부 (솔로 스피드에서 지뢰를 밟아 죽었을 때만)
    var canContinue: Bool { state == .lost && !reviveExploded.isEmpty }

    /// 남은 지뢰 수 = 전체 지뢰 - 꽂은 깃발
    var minesRemaining: Int {
        let flags = grid.reduce(0) { $0 + $1.lazy.filter { $0.isFlagged }.count }
        return difficulty.mineCount - flags
    }

    /// 지뢰 위에 정확히 꽂은 깃발 수
    var correctFlags: Int {
        grid.reduce(0) { $0 + $1.lazy.filter { $0.isFlagged && $0.isMine }.count }
    }
    /// 지뢰가 아닌 칸에 잘못 꽂은 깃발 수(오답)
    var wrongFlags: Int {
        grid.reduce(0) { $0 + $1.lazy.filter { $0.isFlagged && !$0.isMine }.count }
    }
    /// 실수로 열어 터뜨린 지뢰 수(놓친 지뢰)
    var explodedMines: Int {
        grid.reduce(0) { $0 + $1.lazy.filter { $0.exploded }.count }
    }
    /// 지뢰 사냥 점수 = 정답 깃발 − 오답 깃발 − 놓친 지뢰
    var score: Int { correctFlags - wrongFlags - explodedMines }

    /// 지뢰 대결: 내가 차지한 지뢰 수(내 깃발이 꽂힌 지뢰)
    var myMineFlags: Int {
        grid.reduce(0) { $0 + $1.lazy.filter { $0.isMine && $0.flagOwner == .me }.count }
    }
    /// 지뢰 대결: 상대가 차지한 지뢰 수(상대 깃발이 꽂힌 지뢰) — 공유 보드에서 바로 보인다
    var oppMineFlags: Int {
        grid.reduce(0) { $0 + $1.lazy.filter { $0.isMine && $0.flagOwner == .opponent }.count }
    }
    /// 지뢰 대결: 내가 잘못 꽂은 깃발 수(지뢰가 아닌 칸 — 점수에서 −1)
    var myWrongFlags: Int {
        grid.reduce(0) { $0 + $1.lazy.filter { $0.isFlagged && !$0.isMine && $0.flagOwner == .me }.count }
    }
    /// 지뢰 대결: 상대가 잘못 꽂은 깃발 수(지뢰가 아닌 칸 — 상대 점수에서 −1) — 공유 보드에서 바로 보인다
    var oppWrongFlags: Int {
        grid.reduce(0) { $0 + $1.lazy.filter { $0.isFlagged && !$0.isMine && $0.flagOwner == .opponent }.count }
    }
    /// 지뢰 대결 내 점수 = 차지한 지뢰(맞힌 깃발 +1) − 잘못 꽂은 깃발(−1)
    var myDuelScore: Int { myMineFlags - myWrongFlags }
    /// 지뢰 대결 상대 점수 = 상대 차지 지뢰 − 상대 오답 깃발 (공유 보드에서 바로 계산)
    var oppDuelScore: Int { oppMineFlags - oppWrongFlags }
    /// 지뢰 대결: 해소된 지뢰 수(누군가 차지 + 실수로 열린 지뢰). 전부 해소되면 보드 종료.
    private var resolvedMines: Int {
        grid.reduce(0) { $0 + $1.lazy.filter { $0.isMine && ($0.isFlagged || $0.exploded) }.count }
    }

    /// 현재 판의 코드 (난이도 + 시드). 시드가 없으면 nil.
    var boardCode: String? {
        guard let seed else { return nil }
        return Self.makeCode(difficulty: difficulty, seed: seed)
    }

    init() {
        newGame()
    }

    // MARK: - 게임 시작 / 리셋

    /// 랜덤 시드로 새 판. (난이도 변경·새 판 버튼 공용)
    func newGame() {
        startSeeded(seed: Self.randomSeed())
    }

    /// 시작 화면에서 고른 난이도로 새 판을 시작한다.
    /// (난이도 didSet의 자동 재시작을 막고 명시적으로 한 번만 새 판을 만든다)
    func startSolo(difficulty newDifficulty: Difficulty) {
        isReconfiguring = true
        difficulty = newDifficulty
        isReconfiguring = false
        newGame()
    }

    /// 솔로 판: 빈 보드로 시작하고 지뢰는 첫 클릭 때 배치한다(첫 클릭은 절대 지뢰 아님).
    /// 시드는 보관해 두었다가 첫 클릭 칸을 안전 칸으로 삼아 결정적으로 배치한다.
    /// 첫 행동(.ready→.playing)에서 타이머가 시작된다.
    func startSeeded(seed: UInt64) {
        stopTimer()
        isSolo = true
        elapsed = 0
        self.seed = seed
        buildEmptyGrid()        // 지뢰·오픈 없음 — 첫 클릭 때 배치
        minesPlaced = false
        resetReviveState()
        autoFlagTickets = min(autoFlagSupplier(), Self.soloAutoFlagCap(difficulty))   // 새 판 → 보유 인벤토리에서 난이도별 상한까지 채운다
        radarTickets = min(radarSupplier(), difficulty.radarCap)   // 레이더도 난이도별 상한까지
        soloWinResult = nil     // 새 판이므로 이전 클리어 결과(팝업)는 지운다
        state = .ready
    }

    /// 이어하기 관련 기록 초기화 (새 판 시작 시)
    private func resetReviveState() {
        gameOverRevealed.removeAll(keepingCapacity: true)
        reviveExploded.removeAll(keepingCapacity: true)
        goldenAwarded.removeAll(keepingCapacity: true)
        didContinue = false
        usedAutoFlagThisGame = false
    }

    /// 이어하기: 밟은 지뢰는 깃발로 표시하고, 게임오버로 드러난 다른 지뢰는 다시 가린 뒤
    /// 그대로 이어서 진행한다. (이어한 판은 최고기록·랭킹에 남기지 않는다)
    func continueGame() {
        guard state == .lost, !reviveExploded.isEmpty else { return }
        // 게임오버가 자동으로 드러낸 지뢰들을 다시 가린다
        for idx in gameOverRevealed {
            let r = idx / cols, c = idx % cols
            guard inBounds(r, c) else { continue }
            grid[r][c].isRevealed = false
        }
        // 내가 밟은 지뢰는 깃발로 표시해 다시 밟지 않게 한다
        for idx in reviveExploded {
            let r = idx / cols, c = idx % cols
            guard inBounds(r, c) else { continue }
            grid[r][c].isRevealed = false
            grid[r][c].exploded = false
            grid[r][c].isFlagged = true
        }
        // 잘못 세운 깃발(지뢰가 아닌 칸의 깃발)을 모두 해제한다.
        // 보통 잘못된 깃발 때문에 숫자(코드)를 눌러 지뢰가 터지므로, 이어할 땐
        // 그 잘못된 깃발도 치워줘야 같은 실수로 바로 다시 죽지 않고 이어서 풀 수 있다.
        for r in 0..<rows {
            for c in 0..<cols where grid[r][c].isFlagged && !grid[r][c].isMine {
                grid[r][c].isFlagged = false
            }
        }
        gameOverRevealed.removeAll(keepingCapacity: true)
        reviveExploded.removeAll(keepingCapacity: true)
        didContinue = true
        state = .playing
        startTimer()
    }

    /// 멀티 레이스 시작: 공유 시드 + 지정 안전 칸으로 양쪽 동일 보드. 즉시 시작(동시 출발).
    /// (난이도는 호출 전에 양쪽이 동일하게 맞춰 둔다)
    func startSeededGame(seed: UInt64, safeR: Int, safeC: Int, rule: RaceRule = .speed, shared: Bool = false) {
        stopTimer()
        isSolo = false
        elapsed = 0
        self.rule = rule
        self.shared = shared
        self.seed = seed
        buildSeededBoard(seed: seed, safeR: safeR, safeC: safeC)
        resetReviveState()
        // 지뢰 대결(공유): 시작 안전 영역의 열림도 양쪽이 같은 시드라 동일하다.
        minesPlaced = true
        autoFlagTickets = min(autoFlagSupplier(), GachaItem.flag.perGameCap)   // 대전·협동도 보유 인벤토리에서 한 판 상한까지(봇은 0)
        radarTickets = min(radarSupplier(), difficulty.radarCap)   // 레이더도 난이도별 상한까지(봇은 0)
        state = .playing
        startTimer()
    }

    /// 판 코드를 해석해 같은 판을 불러온다. 성공하면 true.
    func loadCode(_ code: String) -> Bool {
        guard let (diff, seed) = Self.parse(code: code) else { return false }
        isReconfiguring = true
        difficulty = diff
        isReconfiguring = false
        startSeeded(seed: seed)
        return true
    }

    /// 얼굴(리셋) 버튼: 같은 판(같은 시드)을 다시 시작한다.
    func resetCurrentGame() {
        if let seed { startSeeded(seed: seed) } else { newGame() }
    }

    // MARK: - 이어하기 (앱 종료/백그라운드 후 솔로 판 복원)

    /// 진행 중인 솔로 판을 저장용 스냅샷으로 만든다. 솔로 + 스피드 + 진행 중(.playing)일 때만 반환.
    /// 보드는 시드로 결정되지만, 열림·깃발 진행 상태를 그대로 살리려 칸 상태를 통째로 담는다.
    func makeResumeSnapshot() -> SoloSnapshot? {
        guard isSolo, rule == .speed, !shared, state == .playing, let seed else { return nil }
        let cells = grid.flatMap { row in
            row.map { SoloSnapshot.CellData(m: $0.isMine, r: $0.isRevealed,
                                            f: $0.isFlagged, x: $0.exploded, a: $0.adjacent,
                                            g: $0.isGolden) }
        }
        return SoloSnapshot(difficulty: difficulty.rawValue, seed: seed,
                            elapsed: elapsed, didContinue: didContinue,
                            usedItem: usedAutoFlagThisGame, cells: cells)
    }

    /// 저장된 스냅샷으로 솔로 판을 그대로 복원하고 즉시 이어서 진행한다(.playing + 타이머).
    /// 데이터가 깨졌으면(난이도/칸 수 불일치) 안전하게 새 판으로 시작한다.
    func restore(from s: SoloSnapshot) {
        guard let diff = Difficulty(rawValue: s.difficulty),
              s.cells.count == diff.rows * diff.cols else { newGame(); return }
        stopTimer()
        isReconfiguring = true
        difficulty = diff
        isReconfiguring = false
        isSolo = true
        rule = .speed
        shared = false
        seed = s.seed
        elapsed = s.elapsed
        minesPlaced = true
        resetReviveState()
        didContinue = s.didContinue   // 부활 쓴 판이면 복원 후 클리어해도 기록 제외 유지
        usedAutoFlagThisGame = s.usedItem ?? true   // 구버전 스냅샷(값 없음)은 보수적으로 '사용'으로 취급(무아이템 칭호 오지급 방지)
        autoFlagTickets = min(autoFlagSupplier(), Self.soloAutoFlagCap(difficulty))   // 복원 판도 보유 인벤토리 기준 난이도별 상한까지
        radarTickets = min(radarSupplier(), difficulty.radarCap)   // 레이더도 난이도별 상한까지
        soloWinResult = nil
        let c = diff.cols
        grid = (0..<diff.rows).map { row in
            (0..<c).map { col -> Cell in
                let d = s.cells[row * c + col]
                var cell = Cell(id: row * c + col)
                cell.isMine = d.m
                cell.isRevealed = d.r
                cell.isFlagged = d.f
                cell.exploded = d.x
                cell.adjacent = d.a
                cell.isGolden = d.g ?? false
                return cell
            }
        }
        // 복원 시점에 이미 깃발이 꽂힌 황금지뢰는 '발견 완료'로 간주해 재보상을 막는다.
        for row in grid {
            for cell in row where cell.isGolden && cell.isFlagged {
                goldenAwarded.insert(cell.id)
            }
        }
        state = .playing
        startTimer()
    }

    private static func randomSeed() -> UInt64 { UInt64(UInt32.random(in: 0...UInt32.max)) }

    private func buildEmptyGrid() {
        var id = 0
        grid = (0..<rows).map { _ in
            (0..<cols).map { _ -> Cell in
                defer { id += 1 }
                return Cell(id: id)
            }
        }
    }

    /// 빈 그리드 + 시드 기반 지뢰 배치 + 안전 칸 영역 오픈 (상태/타이머는 호출자가 설정)
    private func buildSeededBoard(seed: UInt64, safeR: Int, safeC: Int) {
        buildEmptyGrid()
        var rng = SeededGenerator(seed: seed)
        placeMines(safeR: safeR, safeC: safeC, using: &rng)
        floodReveal(from: safeR, safeC)
    }

    // MARK: - 사용자 동작

    /// 왼쪽 클릭: 칸 열기 (이미 열린 숫자면 코드(주변 일괄 오픈) 시도)
    func reveal(_ r: Int, _ c: Int) {
        guard state == .ready || state == .playing else { return }
        onLocalAction?()
        guard inBounds(r, c) else { return }
        // 공유 보드: 상대 깃발이 꽂힌 칸은 못 연다(내 깃발이면 열기 전 무시). 솔로/스피드는 깃발 칸 무시.
        guard !grid[r][c].isFlagged else { return }

        // 지뢰 대결: 이번 동작에서 새로 열린 칸을 모아 끝나고 한 번에 상대에게 전송한다.
        if shared {
            pendingSafe.removeAll(keepingCapacity: true)
            pendingExploded.removeAll(keepingCapacity: true)
        }
        defer { if shared { flushPendingReveals() } }

        // 첫 칸 오픈: 클릭한 칸을 안전 칸으로 삼아 지금 지뢰를 깐다(첫 클릭은 절대 지뢰 아님).
        if !minesPlaced {
            placeSeededMines(safeR: r, safeC: c)
            minesPlaced = true
        }

        // 첫 행동에서 게임 시작 + 타이머.
        if state == .ready {
            state = .playing
            startTimer()
        }

        if grid[r][c].isRevealed {
            chord(r, c)
            return
        }

        if grid[r][c].isMine {
            grid[r][c].isRevealed = true
            grid[r][c].exploded = true
            if shared {
                pendingExploded.append(r * cols + c)   // 이 칸은 상대 보드에도 전송된다
                if rule == .coop {
                    coopGameOver()   // 합동: 누구든 지뢰를 밟으면 함께 패배
                } else {
                    // 지뢰 대결(공유): 죽지 않음. 실수로 연 지뢰는 누구 점수도 아닌 채 '해소'된다.
                    checkClaimEnd()
                }
            } else if rule == .speed {
                reviveExploded.append(r * cols + c)   // 이어하기용: 밟은 지뢰 기록
                gameOver()
            } else {
                // 오프라인 지뢰 대결: 죽지 않고 계속(보드 완료는 checkWin이 판단)
                checkWin()
            }
            return
        }

        floodReveal(from: r, c)
        // 솔로·스피드·합동은 '모든 안전 칸'을 열면 끝(checkWin). 지뢰 대결만 '모든 지뢰 차지'로 끝(checkClaimEnd).
        if !(shared && rule == .score) { checkWin() }
    }

    /// 오른쪽 클릭: 깃발 토글
    func toggleFlag(_ r: Int, _ c: Int) {
        guard state == .ready || state == .playing else { return }
        onLocalAction?()
        guard inBounds(r, c), !grid[r][c].isRevealed else { return }

        // 공유 보드: 깃발은 소유(색)가 있다.
        // - 지뢰 대결: 상대 깃발은 못 건드린다(차지 경쟁).
        // - 합동: 협력이므로 파트너 깃발도 함께 해제할 수 있고, 깃발로 보드가 끝나지 않는다.
        if shared {
            let idx = r * cols + c
            switch grid[r][c].flagOwner {
            case .opponent:
                if rule == .coop {
                    grid[r][c].isFlagged = false         // 합동: 파트너 깃발도 함께 정리 가능
                    grid[r][c].flagOwner = nil
                    onPushFlag?(idx, false)
                }
                return                                   // 지뢰 대결: 상대가 찜한 칸 — 손대지 못함
            case .me:
                grid[r][c].isFlagged = false             // 내 깃발 → 해제
                grid[r][c].flagOwner = nil
                onPushFlag?(idx, false)
            case .none:
                grid[r][c].isFlagged = true              // 새 깃발 → 내 색으로 표시
                grid[r][c].flagOwner = .me
                onPushFlag?(idx, true)
                if rule == .score { checkClaimEnd() }    // 지뢰 대결만 모든 지뢰가 차지되면 종료
            }
            return
        }

        // 보드가 이미 깔려 있으므로 첫 행동이 깃발이어도 타이머를 시작한다.
        if state == .ready {
            state = .playing
            startTimer()
        }
        grid[r][c].isFlagged.toggle()
        if grid[r][c].isFlagged { claimGoldenIfNeeded(r, c) }
    }

    /// 황금지뢰를 깃발로 '발견'했을 때 한 번만 코인 보상 콜백을 부른다(깃발 토글로 중복되지 않게).
    /// 솔로·대전 공유 보드 모두 자연 생성 황금지뢰가 있고, 깃발로 찾으면 개당 코인을 준다.
    private func claimGoldenIfNeeded(_ r: Int, _ c: Int) {
        guard inBounds(r, c) else { return }
        let cell = grid[r][c]
        guard cell.isMine, cell.isFlagged, cell.isGolden else { return }
        let idx = r * cols + c
        guard goldenAwarded.insert(idx).inserted else { return }   // 이미 보상한 칸이면 무시
        onGoldenMineFound?()
    }

    // MARK: - 자동깃발(아이템)

    /// 자동깃발: 펼쳐진 숫자 칸을 골라 그 주변의 '진짜 지뢰'에 자동으로 깃발을 꽂는다.
    /// 솔로뿐 아니라 대전·협동(공유 보드)에서도 쓸 수 있다.
    /// - 대상은 이미 열린 숫자 칸(adjacent > 0)이어야 한다. (닫힌 칸·빈 칸·지뢰 칸엔 못 쓴다)
    /// - 주변의 '닫혀 있고 깃발도 없는 지뢰' 칸에만 깃발을 세운다. 이미 깃발/열린 칸은 건드리지 않는다.
    ///   (공유 보드에선 상대가 차지한 칸도 isFlagged라 자동 제외된다)
    /// - 공유 보드: 세운 깃발을 내 색(flagOwner)으로 표시하고 상대/봇에게 동기화한다.
    ///   지뢰 대결에선 곧 '차지'가 되므로 마지막 지뢰까지 차지되면 보드 종료를 검사한다.
    /// - 새로 깃발을 하나라도 세웠으면 티켓 1 차감 후 true. 세울 게 없으면 소비하지 않고 false.
    /// - 티켓을 써도 최고기록·랭킹에는 정상 기록된다(기본 제공 보조 도구라 허용).
    @discardableResult
    func useAutoFlag(_ r: Int, _ c: Int) -> Bool {
        guard state == .playing else { return false }               // 숫자 칸이 있으려면 이미 진행 중
        guard autoFlagTickets > 0 else { return false }
        guard inBounds(r, c) else { return false }

        let cell = grid[r][c]
        guard cell.isRevealed, !cell.isMine, cell.adjacent > 0 else { return false }   // 열린 숫자 칸만

        // 주변의 '닫혀 있고 깃발 없는 지뢰'를 모은다. (이미 깃발/열린 칸은 그대로)
        var toFlag: [(Int, Int)] = []
        for (dr, dc) in offsets {
            let nr = r + dr, nc = c + dc
            guard inBounds(nr, nc) else { continue }
            let n = grid[nr][nc]
            if n.isMine && !n.isFlagged && !n.isRevealed { toFlag.append((nr, nc)) }
        }
        guard !toFlag.isEmpty else { return false }   // 꽂을 지뢰가 없으면 티켓을 쓰지 않는다

        onLocalAction?()
        autoFlagTickets -= 1
        usedAutoFlagThisGame = true   // 이 판은 '무아이템 클리어' 칭호 대상에서 제외
        onConsumeAutoFlag?()    // 보유 인벤토리에서도 1개 영구 차감
        // 자동깃발을 써도 기록/랭킹에는 정상 반영(이어하기와 달리 제외하지 않는다).

        for (nr, nc) in toFlag {
            grid[nr][nc].isFlagged = true
            claimGoldenIfNeeded(nr, nc)                      // 자동깃발로 황금지뢰를 덮어도 발견 보상
            if shared {
                grid[nr][nc].flagOwner = .me                 // 공유 보드: 내 색으로 차지/표시
                onPushFlag?(nr * cols + nc, true)            // 상대(또는 봇)에게 동기화
            }
        }
        // 지뢰 대결: 자동깃발로 마지막 지뢰까지 차지되면 보드가 끝난다.
        if shared && rule == .score { checkClaimEnd() }
        return true
    }

    // MARK: - 레이더(아이템)

    /// 레이더: 남아 있는 땅(닫힌 비지뢰 칸) 중 '숫자칸'(adjacent > 0)을 무작위로 최대 3칸 열어 준다.
    /// 솔로·대전에서 쓸 수 있다(협동 '너에게 닿기를'·보물찾기 제외). 한 판 상한은 난이도별(`radarCap`).
    /// - 열 숫자칸이 하나도 없으면 티켓을 쓰지 않고 false.
    /// - 빈칸(adjacent == 0)은 열지 않는다(플러드로 과하게 열리는 걸 막아 '숫자칸 3개'만 준다).
    /// - 공유 보드(대전)에서는 연 칸을 상대에게 동기화한다.
    /// - 아이템을 썼으니 '무아이템 클리어' 칭호 대상에서는 제외하되, 기록/랭킹에는 정상 반영한다.
    @discardableResult
    func useRadar() -> Bool {
        guard state == .playing, radarTickets > 0 else { return false }

        // 남아 있는 땅의 '숫자칸'만 후보: 닫힘·비지뢰·깃발 없음·adjacent > 0
        var candidates: [(Int, Int)] = []
        for r in 0..<rows {
            for c in 0..<cols {
                let cell = grid[r][c]
                if !cell.isRevealed && !cell.isMine && !cell.isFlagged && cell.adjacent > 0 {
                    candidates.append((r, c))
                }
            }
        }
        guard !candidates.isEmpty else { return false }   // 열 숫자칸이 없으면 티켓을 쓰지 않는다

        onLocalAction?()
        radarTickets -= 1
        usedAutoFlagThisGame = true   // 아이템을 썼으니 '무아이템 클리어' 칭호 대상에서 제외
        onConsumeRadar?()             // 보유 인벤토리에서도 1개 영구 차감

        if shared {
            pendingSafe.removeAll(keepingCapacity: true)
            pendingExploded.removeAll(keepingCapacity: true)
        }
        for (r, c) in candidates.shuffled().prefix(3) {
            grid[r][c].isRevealed = true
            if shared { pendingSafe.append(r * cols + c) }   // 공유 보드: 연 칸을 상대에게 전송
        }
        if shared { flushPendingReveals() }

        // 안전 칸을 열었으니 보드 완료를 검사한다(지뢰 대결만 '모든 지뢰 차지'로 판단).
        if shared && rule == .score { checkClaimEnd() } else { checkWin() }
        return true
    }

    // MARK: - 내부 로직

    /// 보관해 둔 시드로 지뢰를 배치한다. 첫 클릭 칸을 안전 칸으로 삼는다.
    private func placeSeededMines(safeR: Int, safeC: Int) {
        var rng = SeededGenerator(seed: seed ?? Self.randomSeed())
        placeMines(safeR: safeR, safeC: safeC, using: &rng)
    }

    /// 첫 클릭 칸과 그 주변에는 지뢰를 두지 않는다 (첫 클릭 안전 보장)
    private func placeMines<G: RandomNumberGenerator>(safeR: Int, safeC: Int, using rng: inout G) {
        var forbidden = Set<Int>()
        forbidden.insert(safeR * cols + safeC)
        for (dr, dc) in offsets {
            let nr = safeR + dr, nc = safeC + dc
            if inBounds(nr, nc) { forbidden.insert(nr * cols + nc) }
        }

        var candidates = (0..<(rows * cols)).filter { !forbidden.contains($0) }
        candidates.shuffle(using: &rng)

        let minePositions = Array(candidates.prefix(difficulty.mineCount))
        for p in minePositions {
            grid[p / cols][p % cols].isMine = true
        }

        // 황금지뢰: 솔로·대전 모두, 깐 지뢰 중 1~2개를 무작위로 황금으로 지정한다.
        // 같은 rng(시드)를 쓰므로 같은 판 코드(대전 공유 보드 포함)면 황금 위치도 똑같이 재현된다.
        let goldenCount = min(minePositions.count, Int.random(in: 1...2, using: &rng))
        for p in minePositions.shuffled(using: &rng).prefix(goldenCount) {
            grid[p / cols][p % cols].isGolden = true
        }

        for r in 0..<rows {
            for c in 0..<cols where !grid[r][c].isMine {
                var count = 0
                for (dr, dc) in offsets {
                    let nr = r + dr, nc = c + dc
                    if inBounds(nr, nc) && grid[nr][nc].isMine { count += 1 }
                }
                grid[r][c].adjacent = count
            }
        }
    }

    /// 빈 칸(주변 지뢰 0)을 연쇄적으로 오픈
    private func floodReveal(from sr: Int, _ sc: Int) {
        var stack = [(sr, sc)]
        while let (r, c) = stack.popLast() {
            guard inBounds(r, c) else { continue }
            if grid[r][c].isRevealed || grid[r][c].isFlagged || grid[r][c].isMine { continue }
            grid[r][c].isRevealed = true
            if shared { pendingSafe.append(r * cols + c) }   // 공유 보드: 상대에게 전송할 칸 기록
            if grid[r][c].adjacent == 0 {
                for (dr, dc) in offsets {
                    stack.append((r + dr, c + dc))
                }
            }
        }
    }

    /// 숫자 칸에서 주변의 '확정된 지뢰' 수가 숫자와 같으면 나머지 주변을 일괄 오픈
    private func chord(_ r: Int, _ c: Int) {
        let cell = grid[r][c]
        guard cell.isRevealed, cell.adjacent > 0 else { return }

        // 확정된 지뢰 = 깃발 + 이미 터진 지뢰. 지뢰 대결에선 밟아도 죽지 않고 '터진' 채 남는데,
        // 그 칸도 지뢰가 드러난 자리이므로 깃발과 똑같이 카운트한다. (안 그러면 터진 뒤엔 깃발 수가
        // 숫자에 못 미쳐 주변 일괄 오픈이 영영 안 먹힌다)
        var accounted = 0
        for (dr, dc) in offsets {
            let nr = r + dr, nc = c + dc
            guard inBounds(nr, nc) else { continue }
            if grid[nr][nc].isFlagged || grid[nr][nc].exploded { accounted += 1 }
        }
        guard accounted == cell.adjacent else { return }

        var detonated = false   // 지뢰 대결: 코드로 지뢰가 터졌나(터졌으면 이 숫자 주변 내 깃발을 정리)
        for (dr, dc) in offsets {
            let nr = r + dr, nc = c + dc
            guard inBounds(nr, nc) else { continue }
            if grid[nr][nc].isFlagged || grid[nr][nc].isRevealed { continue }
            if grid[nr][nc].isMine {
                grid[nr][nc].isRevealed = true
                grid[nr][nc].exploded = true
                if shared {
                    pendingExploded.append(nr * cols + nc)   // 이 칸은 상대 보드에도 전송된다
                    if rule == .coop {
                        coopGameOver()   // 합동: 일괄 오픈으로 지뢰를 건드려도 함께 패배
                        return
                    }
                    detonated = true
                    continue                                 // 지뢰 대결: 죽지 않고 해소만
                }
                if rule == .speed {
                    reviveExploded.append(nr * cols + nc)   // 이어하기용: 밟은 지뢰 기록
                    gameOver()
                    return
                }
                // 오프라인 지뢰 대결: −1 페널티만, 계속 진행
                detonated = true
                continue
            }
            floodReveal(from: nr, nc)
        }
        // 지뢰 대결: 코드로 지뢰가 터졌다 = 이 숫자 주변에 내가 잘못 꽂은 깃발이 있다는 뜻 →
        // 내 깃발만 떼어 다시 꽂게 한다(보물찾기 clearFlagsAround와 동일한 손맛).
        if rule == .score, detonated { clearMyFlagsAround(r, c) }
        // 합동·솔로·스피드는 모든 안전 칸으로 승리(checkWin), 지뢰 대결만 모든 지뢰 차지로 종료(checkClaimEnd).
        if shared && rule == .score { checkClaimEnd() } else { checkWin() }
    }

    /// 지뢰 대결: 코드로 지뢰가 터지면 이 숫자 주변에 내가 잘못 꽂은 깃발이 있다는 뜻이다.
    /// 내 깃발만(상대 깃발=상대 차지라 손대지 않는다) 모두 떼어 다시 꽂을 수 있게 하고, 뗀 깃발은 상대에게도 동기화한다.
    /// 맞은 깃발까지 함께 떼어(어느 깃발이 맞았는지 새어 나가지 않게) 보물찾기와 동일하게 동작시킨다.
    /// 오프라인 지뢰 대결은 깃발 소유자가 없으므로(nil) "상대 것이 아닌" 모든 깃발을 정리 대상으로 본다.
    private func clearMyFlagsAround(_ r: Int, _ c: Int) {
        for (dr, dc) in offsets {
            let nr = r + dr, nc = c + dc
            guard inBounds(nr, nc) else { continue }
            guard grid[nr][nc].isFlagged, grid[nr][nc].flagOwner != .opponent else { continue }
            grid[nr][nc].isFlagged = false
            grid[nr][nc].flagOwner = nil
            onPushFlag?(nr * cols + nc, false)
        }
    }

    private func gameOver() {
        state = .lost
        stopTimer()
        // 이어하기를 위해, 게임오버가 새로 드러낸 지뢰만 기록해 둔다(이어하면 다시 가린다).
        gameOverRevealed.removeAll(keepingCapacity: true)
        for r in 0..<rows {
            for c in 0..<cols where grid[r][c].isMine && !grid[r][c].isRevealed {
                grid[r][c].isRevealed = true
                gameOverRevealed.append(r * cols + c)
            }
        }
    }

    /// 합동(공유 보드): 누구든 지뢰를 밟으면 둘 다 패배. 남은 지뢰를 공개하고 보드를 멈춘다.
    /// (이어하기는 없다 — 협동 한 판의 결과로 끝난다)
    private func coopGameOver() {
        guard state == .playing else { return }   // 이미 끝났으면(상대가 먼저 밟음 등) 무시
        state = .lost
        stopTimer()
        for r in 0..<rows {
            for c in 0..<cols where grid[r][c].isMine && !grid[r][c].isRevealed {
                grid[r][c].isRevealed = true
            }
        }
    }

    /// 보드 완료 판정: 지뢰가 아닌 칸을 모두 열면 보드가 끝난다(.won).
    /// - 스피드: 먼저 끝낸 사람이 승(레이스 쪽에서 판단). 끝나면 남은 지뢰 자동 깃발 + 최고 기록 갱신.
    /// - 지뢰 대결: "보드가 끝난" 신호일 뿐, 승패는 양쪽 점수(찾은 지뢰) 비교로 정한다.
    ///   따라서 깃발을 건드리지 않고(점수 보존), 솔로 기록도 남기지 않는다.
    private func checkWin() {
        for row in grid {
            for cell in row where !cell.isMine && !cell.isRevealed {
                return
            }
        }
        state = .won
        stopTimer()
        guard rule == .speed else { return }
        // 이어하기를 쓴 판은 기록·랭킹에 남기지 않는다(공정성).
        if !didContinue {
            recordWin()
            if isSolo { onSoloWin?(difficulty, elapsed, !usedAutoFlagThisGame) }   // 솔로 클리어만 랭킹에 기록
        }
        for r in 0..<rows {
            for c in 0..<cols where grid[r][c].isMine {
                grid[r][c].isFlagged = true
            }
        }
    }

    // MARK: - 지뢰 대결(공유 보드)

    /// 모든 지뢰가 해소(차지 또는 실수로 열림)되면 보드가 끝난다. 승패는 RaceViewModel이 점수로 정한다.
    private func checkClaimEnd() {
        guard shared, state == .playing else { return }
        if resolvedMines >= difficulty.mineCount {
            state = .won            // "보드 끝남" 신호 — 승패는 내/상대 차지 수 비교
            stopTimer()
        }
    }

    /// 이번 동작에서 새로 열린 칸들을 상대에게 한 번에 전송한다.
    private func flushPendingReveals() {
        guard !pendingSafe.isEmpty || !pendingExploded.isEmpty else { return }
        onPushReveal?(pendingSafe, pendingExploded)
        pendingSafe.removeAll(keepingCapacity: true)
        pendingExploded.removeAll(keepingCapacity: true)
    }

    /// 서버(공유 보드)의 최신 상태를 로컬 보드에 반영한다.
    /// 내 깃발은 로컬이 우선(낙관적)이라 건드리지 않고, 상대 깃발·열림만 병합한다.
    func applySharedState(_ s: SharedBoardState) {
        guard shared else { return }
        for idx in s.revealed { reveal(index: idx, asMine: false) }
        for idx in s.exploded { reveal(index: idx, asMine: true) }

        let opp = Set(s.oppFlags)
        for r in 0..<rows {
            for c in 0..<cols {
                guard !grid[r][c].isRevealed else { continue }
                let idx = r * cols + c
                if opp.contains(idx) {
                    grid[r][c].isFlagged = true
                    grid[r][c].flagOwner = .opponent      // 서버가 상대 소유로 확정
                } else if grid[r][c].flagOwner == .opponent {
                    grid[r][c].isFlagged = false           // 상대가 깃발을 뺐다
                    grid[r][c].flagOwner = nil
                }
            }
        }
        // 합동: 상대가 지뢰를 밟았으면(전파된 exploded) 함께 패배, 아니면 모든 안전 칸이 열렸는지로 승리 판정.
        // 지뢰 대결: 모든 지뢰가 차지/해소되면 종료.
        if rule == .coop {
            if explodedMines > 0 { coopGameOver() } else { checkWin() }
        } else {
            checkClaimEnd()
        }
    }

    /// 공유 보드에서 한 칸을 열림 상태로 반영(상대 동작 수신용).
    private func reveal(index idx: Int, asMine: Bool) {
        let r = idx / cols, c = idx % cols
        guard inBounds(r, c) else { return }
        grid[r][c].isRevealed = true
        if asMine { grid[r][c].exploded = true }
        grid[r][c].isFlagged = false
        grid[r][c].flagOwner = nil
    }

    // MARK: - 판 코드 / 최고 기록

    /// 난이도 + 시드 → 사람이 주고받기 쉬운 코드. 예: "I-3F8A2C"
    static func makeCode(difficulty: Difficulty, seed: UInt64) -> String {
        let s = String(seed & 0xFFFF_FFFF, radix: 36, uppercase: true)
        return "\(difficulty.code)-\(s)"
    }

    /// 코드 → (난이도, 시드). 대소문자/공백/대시 등은 무시한다. 형식이 틀리면 nil.
    static func parse(code: String) -> (Difficulty, UInt64)? {
        let cleaned = code.uppercased().filter { $0.isLetter || $0.isNumber }
        guard let first = cleaned.first, let diff = Difficulty(code: first) else { return nil }
        let seedPart = String(cleaned.dropFirst())
        guard !seedPart.isEmpty, let seed = UInt64(seedPart, radix: 36) else { return nil }
        return (diff, seed)
    }

    /// 같은 코드 판에 대한 내 최고 클리어 시간(초). 없으면 nil.
    func bestTime(forCode code: String) -> Int? {
        let v = UserDefaults.standard.integer(forKey: Self.bestKey(code))
        return v > 0 ? v : nil
    }

    private static func bestKey(_ code: String) -> String { "best_\(code)" }

    /// 승리 시 이 판(코드)의 최고 기록 갱신
    private func recordWin() {
        guard let code = boardCode else { return }
        let key = Self.bestKey(code)
        let prev = UserDefaults.standard.integer(forKey: key)
        if prev == 0 || elapsed < prev {
            UserDefaults.standard.set(elapsed, forKey: key)
        }
    }

    // MARK: - 타이머

    private func startTimer() {
        stopTimer()
        timer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                if self.state == .playing && self.elapsed < 999 {
                    self.elapsed += 1
                }
            }
        }
    }

    private func stopTimer() {
        timer?.invalidate()
        timer = nil
    }

    private func inBounds(_ r: Int, _ c: Int) -> Bool {
        r >= 0 && r < rows && c >= 0 && c < cols
    }
}

/// 솔로 판 이어하기용 스냅샷 — 앱이 백그라운드로 갈 때 저장하고, 다시 켜면 같은 판을 복원한다.
/// 칸 상태를 통째로 담아도 최고급(720칸)이 수 KB라 부담이 없다(서버 불필요, 전부 로컬).
struct SoloSnapshot: Codable {
    struct CellData: Codable {
        var m: Bool   // 지뢰
        var r: Bool   // 열림
        var f: Bool   // 깃발
        var x: Bool   // 터짐
        var a: Int    // 주변 지뢰 수
        var g: Bool?  // 황금지뢰 (구버전 스냅샷엔 없으므로 옵셔널 → nil은 false로 취급)
    }
    let difficulty: String   // Difficulty.rawValue
    let seed: UInt64
    let elapsed: Int
    let didContinue: Bool    // 부활(이어하기) 쓴 판인지 — 기록 제외 유지용
    var usedItem: Bool?      // 아이템(자동깃발)을 이미 쓴 판인지 — 무아이템 칭호 판정용(구버전 스냅샷엔 없어 옵셔널)
    let cells: [CellData]    // row-major, 길이 = rows*cols
}

/// 솔로 이어하기 스냅샷 보관소(UserDefaults). 한 슬롯만 유지한다.
enum SoloResumeStore {
    private static let key = "solo.resume.snapshot"

    static func save(_ s: SoloSnapshot) {
        guard let data = try? JSONEncoder().encode(s) else { return }
        UserDefaults.standard.set(data, forKey: key)
    }
    static func load() -> SoloSnapshot? {
        guard let data = UserDefaults.standard.data(forKey: key) else { return nil }
        return try? JSONDecoder().decode(SoloSnapshot.self, from: data)
    }
    static func clear() { UserDefaults.standard.removeObject(forKey: key) }
}
