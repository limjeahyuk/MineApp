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

    var id: String { rawValue }

    var rows: Int {
        switch self {
        case .beginner: return 9
        case .intermediate: return 16
        case .expert: return 30   // 세로로 긴 형태 (폰 화면에 맞춤)
        }
    }

    var cols: Int {
        switch self {
        case .beginner: return 9
        case .intermediate: return 16
        case .expert: return 16
        }
    }

    var mineCount: Int {
        switch self {
        case .beginner: return 10
        case .intermediate: return 40
        case .expert: return 99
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

@MainActor
final class GameModel: ObservableObject {

    @Published private(set) var grid: [[Cell]] = []
    @Published private(set) var state: GameState = .ready
    @Published private(set) var elapsed: Int = 0
    @Published var difficulty: Difficulty = .beginner {
        didSet {
            guard difficulty != oldValue else { return }
            newGame()
        }
    }

    /// 멀티(레이스) 공유 시드. nil이면 싱글플레이(랜덤 배치).
    private(set) var seed: UInt64?

    private var minesPlaced = false
    private var timer: Timer?
    private let offsets = [(-1,-1),(-1,0),(-1,1),(0,-1),(0,1),(1,-1),(1,0),(1,1)]

    var rows: Int { difficulty.rows }
    var cols: Int { difficulty.cols }

    /// 남은 지뢰 수 = 전체 지뢰 - 꽂은 깃발
    var minesRemaining: Int {
        let flags = grid.reduce(0) { $0 + $1.lazy.filter { $0.isFlagged }.count }
        return difficulty.mineCount - flags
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
        state = .ready
        var id = 0
        grid = (0..<rows).map { _ in
            (0..<cols).map { _ -> Cell in
                defer { id += 1 }
                return Cell(id: id)
            }
        }
    }

    /// 멀티 레이스 시작: 공유 시드로 양쪽이 동일한 보드를 만들고, 지정한 안전 칸을 미리 연다.
    /// (난이도는 호출 전에 양쪽이 동일하게 맞춰 둔다)
    func startSeededGame(seed: UInt64, safeR: Int, safeC: Int) {
        stopTimer()
        elapsed = 0
        self.seed = seed
        minesPlaced = false
        var id = 0
        grid = (0..<rows).map { _ in
            (0..<cols).map { _ -> Cell in
                defer { id += 1 }
                return Cell(id: id)
            }
        }
        var rng = SeededGenerator(seed: seed)
        placeMines(safeR: safeR, safeC: safeC, using: &rng)
        minesPlaced = true
        state = .playing
        floodReveal(from: safeR, safeC)   // 양쪽 동일한 시작 지점 오픈
        startTimer()
    }

    // MARK: - 사용자 동작

    /// 왼쪽 클릭: 칸 열기 (이미 열린 숫자면 코드(주변 일괄 오픈) 시도)
    func reveal(_ r: Int, _ c: Int) {
        guard state == .ready || state == .playing else { return }
        guard inBounds(r, c) else { return }
        guard !grid[r][c].isFlagged else { return }

        if !minesPlaced {
            var rng = SystemRandomNumberGenerator()
            placeMines(safeR: r, safeC: c, using: &rng)
            minesPlaced = true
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
        for r in 0..<rows {
            for c in 0..<cols where grid[r][c].isMine {
                grid[r][c].isFlagged = true
            }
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
