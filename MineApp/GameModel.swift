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
        case .ultimate: return 18    // 가로로 긴 초대형 (가로 화면용)
        }
    }

    var cols: Int {
        switch self {
        case .beginner: return 9
        case .intermediate: return 16
        case .expert: return 16
        case .ultimate: return 40
        }
    }

    var mineCount: Int {
        switch self {
        case .beginner: return 10
        case .intermediate: return 40
        case .expert: return 99
        case .ultimate: return 180
        }
    }

    /// 가로 화면이 어울리는 난이도(가로로 긴 판)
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

/// 한 칸의 상태
struct Cell: Identifiable {
    let id: Int
    var isMine = false
    var isRevealed = false
    var isFlagged = false
    var exploded = false      // 밟아서 터진 지뢰
    var adjacent = 0          // 주변 지뢰 수
}

/// 게임 진행 상태
enum GameState {
    case ready    // 첫 클릭 전
    case playing
    case won
    case lost
}

/// 게임 모드
enum GameMode {
    case solo     // 혼자: 매번 랜덤, 첫 클릭 위치 기준 안전 배치
    case versus   // 대전: 판 코드(시드)로 고정된 같은 판, 안전 시작 칸 자동 오픈
}

@MainActor
final class GameModel: ObservableObject {

    @Published private(set) var grid: [[Cell]] = []
    @Published private(set) var state: GameState = .ready
    @Published private(set) var elapsed: Int = 0
    @Published var difficulty: Difficulty = .beginner {
        didSet {
            guard !isReconfiguring, difficulty != oldValue else { return }
            // 난이도를 바꾸면 현재 모드에 맞춰 새 게임을 시작한다.
            switch mode {
            case .solo:   newGame()
            case .versus: newRandomVersus()
            }
        }
    }
    /// 현재 모드 (혼자 / 판 코드 대전)
    @Published private(set) var mode: GameMode = .solo

    /// 멀티(레이스)·대전 공유 시드. nil이면 싱글플레이(랜덤 배치).
    private(set) var seed: UInt64?

    private var minesPlaced = false
    private var isReconfiguring = false   // 내부에서 difficulty를 바꿀 때 didSet 재진입 방지
    private var timer: Timer?
    private let offsets = [(-1,-1),(-1,0),(-1,1),(0,-1),(0,1),(1,-1),(1,0),(1,1)]

    var rows: Int { difficulty.rows }
    var cols: Int { difficulty.cols }

    /// 남은 지뢰 수 = 전체 지뢰 - 꽂은 깃발
    var minesRemaining: Int {
        let flags = grid.reduce(0) { $0 + $1.lazy.filter { $0.isFlagged }.count }
        return difficulty.mineCount - flags
    }

    /// 현재 대전 판의 코드. 대전 모드가 아니면 nil.
    var boardCode: String? {
        guard mode == .versus, let seed else { return nil }
        return Self.makeCode(difficulty: difficulty, seed: seed)
    }

    init() {
        newGame()
    }

    // MARK: - 게임 시작 / 리셋

    func newGame() {
        stopTimer()
        elapsed = 0
        minesPlaced = false
        seed = nil
        mode = .solo
        state = .ready
        buildEmptyGrid()
    }

    /// 시작 화면에서 고른 난이도로 혼자(solo) 새 게임을 시작한다.
    /// (난이도 didSet의 자동 재시작을 막고 명시적으로 한 번만 새 판을 만든다)
    func startSolo(difficulty newDifficulty: Difficulty) {
        isReconfiguring = true
        difficulty = newDifficulty
        isReconfiguring = false
        newGame()
    }

    /// 시작 화면에서 고른 난이도로 판 코드 대전을 시작한다. (랜덤 시드의 새 판)
    func startVersus(difficulty newDifficulty: Difficulty) {
        isReconfiguring = true
        difficulty = newDifficulty
        isReconfiguring = false
        newRandomVersus()
    }

    /// 멀티 레이스 시작: 공유 시드 + 지정 안전 칸으로 양쪽 동일 보드. 즉시 시작(동시 출발).
    /// (난이도는 호출 전에 양쪽이 동일하게 맞춰 둔다)
    func startSeededGame(seed: UInt64, safeR: Int, safeC: Int) {
        stopTimer()
        elapsed = 0
        self.seed = seed
        buildSeededBoard(seed: seed, safeR: safeR, safeC: safeC)
        state = .playing
        startTimer()
    }

    /// 판 코드 대전 시작: 시드로 안전 칸까지 결정해 양쪽이 완전히 같은 판을 만든다.
    /// 레이스(동시 출발)와 달리 ready로 두고, 각자의 첫 행동에서 타이머가 시작된다.
    func startVersus(seed: UInt64) {
        stopTimer()
        elapsed = 0
        mode = .versus
        self.seed = seed
        // 안전 시작 칸도 시드로 결정 → 같은 코드면 시작 화면까지 동일
        var gen = SeededGenerator(seed: seed)
        let idx = Int(gen.next() % UInt64(rows * cols))
        buildSeededBoard(seed: seed, safeR: idx / cols, safeC: idx % cols)
        state = .ready
    }

    /// 대전 카운트다운(3·2·1)이 끝나는 순간 호출 — 타이머를 시작해 동시 출발한다.
    func beginVersusPlay() {
        guard mode == .versus, state == .ready else { return }
        state = .playing
        startTimer()
    }

    /// 대전: 랜덤 시드로 새 판
    func newRandomVersus() {
        startVersus(seed: UInt64(UInt32.random(in: 0...UInt32.max)))
    }

    /// 대전: 판 코드를 해석해 같은 판을 불러온다. 성공하면 true.
    func loadVersus(code: String) -> Bool {
        guard let (diff, seed) = Self.parse(code: code) else { return false }
        isReconfiguring = true
        difficulty = diff
        isReconfiguring = false
        startVersus(seed: seed)
        return true
    }

    /// 혼자 ↔ 대전 모드 전환
    func setMode(_ newMode: GameMode) {
        guard newMode != mode else { return }
        switch newMode {
        case .solo:   newGame()
        case .versus: newRandomVersus()
        }
    }

    /// 얼굴(리셋) 버튼: 현재 모드 기준 재시작. 대전이면 같은 판(같은 시드) 재도전.
    func resetCurrentGame() {
        switch mode {
        case .solo:
            newGame()
        case .versus:
            if let seed { startVersus(seed: seed) }
            else { newRandomVersus() }
        }
    }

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
        minesPlaced = false
        buildEmptyGrid()
        var rng = SeededGenerator(seed: seed)
        placeMines(safeR: safeR, safeC: safeC, using: &rng)
        minesPlaced = true
        floodReveal(from: safeR, safeC)
    }

    // MARK: - 사용자 동작

    /// 왼쪽 클릭: 칸 열기 (이미 열린 숫자면 코드(주변 일괄 오픈) 시도)
    func reveal(_ r: Int, _ c: Int) {
        guard state == .ready || state == .playing else { return }
        guard inBounds(r, c) else { return }
        guard !grid[r][c].isFlagged else { return }

        // 첫 행동에서 게임 시작 + 타이머. 혼자 모드는 이때 지뢰를 배치하고,
        // 대전 모드는 이미 시드로 배치돼 있으므로 타이머만 시작한다.
        if state == .ready {
            if !minesPlaced {
                var rng = SystemRandomNumberGenerator()
                placeMines(safeR: r, safeC: c, using: &rng)
                minesPlaced = true
            }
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
            gameOver()
            return
        }

        floodReveal(from: r, c)
        checkWin()
    }

    /// 오른쪽 클릭: 깃발 토글
    func toggleFlag(_ r: Int, _ c: Int) {
        guard state == .ready || state == .playing else { return }
        guard inBounds(r, c), !grid[r][c].isRevealed else { return }
        // 대전 모드는 보드가 이미 깔려 있으므로 첫 행동이 깃발이어도 타이머를 시작한다.
        if state == .ready && minesPlaced {
            state = .playing
            startTimer()
        }
        grid[r][c].isFlagged.toggle()
    }

    // MARK: - 내부 로직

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

        for p in candidates.prefix(difficulty.mineCount) {
            grid[p / cols][p % cols].isMine = true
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
            if grid[r][c].adjacent == 0 {
                for (dr, dc) in offsets {
                    stack.append((r + dr, c + dc))
                }
            }
        }
    }

    /// 숫자 칸에서 주변 깃발 수가 숫자와 같으면 나머지 주변을 일괄 오픈
    private func chord(_ r: Int, _ c: Int) {
        let cell = grid[r][c]
        guard cell.isRevealed, cell.adjacent > 0 else { return }

        var flags = 0
        for (dr, dc) in offsets {
            let nr = r + dr, nc = c + dc
            if inBounds(nr, nc) && grid[nr][nc].isFlagged { flags += 1 }
        }
        guard flags == cell.adjacent else { return }

        for (dr, dc) in offsets {
            let nr = r + dr, nc = c + dc
            guard inBounds(nr, nc) else { continue }
            if grid[nr][nc].isFlagged || grid[nr][nc].isRevealed { continue }
            if grid[nr][nc].isMine {
                grid[nr][nc].isRevealed = true
                grid[nr][nc].exploded = true
                gameOver()
                return
            }
            floodReveal(from: nr, nc)
        }
        checkWin()
    }

    private func gameOver() {
        state = .lost
        stopTimer()
        for r in 0..<rows {
            for c in 0..<cols where grid[r][c].isMine {
                grid[r][c].isRevealed = true
            }
        }
    }

    private func checkWin() {
        for row in grid {
            for cell in row where !cell.isMine && !cell.isRevealed {
                return
            }
        }
        state = .won
        stopTimer()
        recordWin()
        for r in 0..<rows {
            for c in 0..<cols where grid[r][c].isMine {
                grid[r][c].isFlagged = true
            }
        }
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

    /// 대전 승리 시 최고 기록 갱신
    private func recordWin() {
        guard mode == .versus, let code = boardCode else { return }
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
