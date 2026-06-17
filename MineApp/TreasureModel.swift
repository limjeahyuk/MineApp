import SwiftUI
import Combine

/// 보물찾기(Phase 1 오프라인 프로토타입) — 한 보드에서 꼭짓점→중앙 보물까지 길을 뚫는 핵심 메커닉 검증용.
///
/// 검증 대상:
/// - 보드 생성: 중앙 보물 + 꼭짓점→중앙 안전 통로 보장 + 중앙으로 갈수록 지뢰 밀도↑
/// - 클릭 규칙: "열린 칸 근처(프런티어)"만 열 수 있음 (시작 꼭짓점은 예외)
/// - 지뢰 패널티: 밟으면 죽지 않고 주변 5×5가 닫힘으로 리셋 + 그 안 지뢰 재배치
/// - 승리: 중앙 보물 칸을 열면 승
///
/// (절반 분할·공격·실시간 동기화는 Phase 2 멀티에서 추가)
@MainActor
final class TreasureModel: ObservableObject {

    struct TCell {
        var isMine = false
        var isRevealed = false
        var isFlagged = false
        var adjacent = 0
        var isTreasure = false
        var onPath = false      // 보장된 안전 통로(지뢰 배치/재배치에서 항상 제외)
    }

    let size: Int               // 홀수(정중앙 1칸 보장)
    let startR = 0
    let startC = 0
    var center: Int { size / 2 }
    private(set) var seed: UInt64 = 0   // 현재 판 시드(멀티: 양쪽이 같은 시드 → 동일 보드)

    @Published private(set) var grid: [[TCell]] = []
    @Published private(set) var state: GameState = .ready
    @Published private(set) var elapsed = 0
    @Published private(set) var minesHit = 0          // 지뢰 밟은 횟수(패널티 발동 수)
    @Published private(set) var revealedCount = 0
    /// 지뢰를 밟은 칸의 폭발 효과 — 잠시 뒤 자동으로 사라진다. 뷰가 이 목록을 그린다.
    @Published private(set) var blasts: [Blast] = []

    struct Blast: Identifiable, Equatable {
        let id = UUID()
        let r: Int
        let c: Int
    }

    private var timer: Timer?
    private static let neighbors = [(-1,-1),(-1,0),(-1,1),(0,-1),(0,1),(1,-1),(1,0),(1,1)]

    init(size: Int = 51) {
        self.size = size | 1    // 짝수면 +1 해서 홀수로(정중앙 보장)
        newGame()
    }

    deinit { timer?.invalidate() }

    // MARK: - 파생 값

    var mineCount: Int { grid.reduce(0) { $0 + $1.lazy.filter { $0.isMine }.count } }
    var flagCount: Int { grid.reduce(0) { $0 + $1.lazy.filter { $0.isFlagged }.count } }
    var won: Bool { state == .won }
    func inBounds(_ r: Int, _ c: Int) -> Bool { r >= 0 && r < size && c >= 0 && c < size }

    /// 진행률 0~1 — 열린 칸 중 중앙(보물)에 가장 가까운 거리로 환산(시작 코너=0, 중앙 도달=1).
    /// 레이스에서 "누가 보물에 더 가까운지"를 보여주는 지표.
    var progress: Double {
        let cd = Double(center)
        let maxDist = (cd * cd * 2).squareRoot()       // 코너→중앙 거리
        guard maxDist > 0 else { return 0 }
        var minDist = maxDist
        for r in 0..<size {
            for c in 0..<size where grid[r][c].isRevealed {
                let d = (pow(Double(r - center), 2) + pow(Double(c - center), 2)).squareRoot()
                if d < minDist { minDist = d }
            }
        }
        return max(0, min(1, 1 - minDist / maxDist))
    }

    // MARK: - 시작 / 생성

    /// 랜덤 시드로 새 판(솔로).
    func newGame() {
        start(seed: UInt64(UInt32.random(in: 0...UInt32.max)))
    }

    /// 시드로 판을 시작한다. 멀티에서는 양쪽이 같은 시드를 받아 동일한 보드를 만든다.
    func start(seed: UInt64) {
        self.seed = seed
        var rng = SeededGenerator(seed: seed)
        generate(using: &rng)
        elapsed = 0
        minesHit = 0
        revealedCount = 0
        blasts.removeAll()
        state = .playing
        revealFlood(startR, startC)   // 시작 꼭짓점 자동 오픈
        startTimer()
    }

    private func generate<G: RandomNumberGenerator>(using rng: inout G) {
        var g = Array(repeating: Array(repeating: TCell(), count: size), count: size)
        let c = center
        // 보물은 가운데 3×3(9칸) 블록. 모두 안전(지뢰 배치에서 제외).
        for dr in -1...1 {
            for dc in -1...1 where inBounds(c + dr, c + dc) {
                g[c + dr][c + dc].isTreasure = true
            }
        }

        // 1) 안전 통로: 꼭짓점 → 중앙. 8방향 연결이라 프런티어로 따라갈 수 있다.
        for (r, cc) in carvePath(from: (startR, startC), to: (c, c), using: &rng) {
            g[r][cc].onPath = true
        }

        // 2) 지뢰 배치: 통로·보물·시작 안전영역 제외, 중앙에 가까울수록 확률↑
        for r in 0..<size {
            for cc in 0..<size {
                if g[r][cc].onPath || g[r][cc].isTreasure { continue }
                if abs(r - startR) <= 1 && abs(cc - startC) <= 1 { continue }   // 첫 클릭 안전영역
                if Double.random(in: 0..<1, using: &rng) < mineProbability(r, cc) {
                    g[r][cc].isMine = true
                }
            }
        }
        grid = g
        recomputeAllAdjacency()
    }

    /// 중앙에 가까울수록 높은 지뢰 확률(0.10 ~ 0.42).
    private func mineProbability(_ r: Int, _ c: Int) -> Double {
        let cd = Double(center)
        let maxDist = cd * 1.41421356                 // 코너→중앙 대각 거리 근사
        let d = (pow(Double(r - center), 2) + pow(Double(c - center), 2)).squareRoot()
        let t = max(0, 1 - d / maxDist)               // 중앙=1, 먼 코너=0
        return 0.10 + 0.32 * t
    }

    /// 꼭짓점→중앙 8방향 연결 경로(중앙 방향 우선 + 약간의 지그재그).
    private func carvePath<G: RandomNumberGenerator>(from: (Int, Int), to: (Int, Int), using rng: inout G) -> [(Int, Int)] {
        var path: [(Int, Int)] = [from]
        var (r, c) = from
        let (tr, tc) = to
        var guardCount = 0
        // 살짝 흔들며 중앙으로
        while (r, c) != (tr, tc) && guardCount < size * 6 {
            guardCount += 1
            var dr = (tr > r) ? 1 : (tr < r ? -1 : 0)
            var dc = (tc > c) ? 1 : (tc < c ? -1 : 0)
            if Double.random(in: 0..<1, using: &rng) < 0.30 {
                if Bool.random(using: &rng) { dr = [-1, 0, 1].randomElement(using: &rng)! }
                else { dc = [-1, 0, 1].randomElement(using: &rng)! }
            }
            r = min(size - 1, max(0, r + dr))
            c = min(size - 1, max(0, c + dc))
            path.append((r, c))
        }
        // 못 닿았으면 직선으로 마무리(항상 중앙 도달 보장)
        while (r, c) != (tr, tc) {
            r += (tr > r) ? 1 : (tr < r ? -1 : 0)
            c += (tc > c) ? 1 : (tc < c ? -1 : 0)
            path.append((r, c))
        }
        return path
    }

    private func recomputeAllAdjacency() {
        for r in 0..<size {
            for c in 0..<size where !grid[r][c].isMine {
                var n = 0
                for (dr, dc) in Self.neighbors where inBounds(r + dr, c + dc) {
                    if grid[r + dr][c + dc].isMine { n += 1 }
                }
                grid[r][c].adjacent = n
            }
        }
    }

    // MARK: - 입력

    /// "열린 칸 근처"인지 — 8이웃 중 열린 칸이 하나라도 있으면 클릭 가능.
    func isFrontier(_ r: Int, _ c: Int) -> Bool {
        for (dr, dc) in Self.neighbors where inBounds(r + dr, c + dc) {
            if grid[r + dr][c + dc].isRevealed { return true }
        }
        return false
    }

    func tap(_ r: Int, _ c: Int) {
        guard state == .playing, inBounds(r, c) else { return }
        let cell = grid[r][c]
        guard !cell.isRevealed, !cell.isFlagged, isFrontier(r, c) else { return }

        if cell.isMine {
            minesHit += 1
            emitBlast(r, c)
            Haptics.notify(.error)
            penaltyReset(around: r, c)
            return
        }
        revealFlood(r, c)
        Haptics.tap()
        if treasureRevealed { winGame() }
    }

    func toggleFlag(_ r: Int, _ c: Int) {
        guard state == .playing, inBounds(r, c) else { return }
        guard !grid[r][c].isRevealed else { return }   // 닫힌 칸이면 어디든 깃발 가능(표시용)
        grid[r][c].isFlagged.toggle()
        Haptics.tap()
    }

    /// 탭 한 번 — 닫힌 칸이면 열기, 열린 숫자면 코드(주변 일괄 열기).
    func primaryTap(_ r: Int, _ c: Int) {
        guard inBounds(r, c) else { return }
        if grid[r][c].isRevealed { chord(r, c) } else { tap(r, c) }
    }

    /// 코드(chord): 열린 숫자 주변 깃발 수가 숫자와 같으면 남은 닫힌 칸을 한꺼번에 연다.
    /// (본 게임과 동일한 "숫자 탭 = 주변 일괄 열기")
    func chord(_ r: Int, _ c: Int) {
        guard state == .playing, inBounds(r, c) else { return }
        let cell = grid[r][c]
        guard cell.isRevealed, cell.adjacent > 0 else { return }
        var flags = 0
        var covered: [(Int, Int)] = []
        for (dr, dc) in Self.neighbors where inBounds(r + dr, c + dc) {
            let n = grid[r + dr][c + dc]
            if n.isFlagged { flags += 1 }
            else if !n.isRevealed { covered.append((r + dr, c + dc)) }
        }
        guard flags == cell.adjacent, !covered.isEmpty else { return }
        var hitMine = false
        for (nr, nc) in covered where !grid[nr][nc].isFlagged {
            if grid[nr][nc].isMine {
                minesHit += 1; hitMine = true
                emitBlast(nr, nc)
                penaltyReset(around: nr, nc)
            } else {
                revealFlood(nr, nc)
            }
        }
        if hitMine { Haptics.notify(.error) } else { Haptics.tap() }
        if state == .playing && treasureRevealed { winGame() }
    }

    /// 보물(3×3) 중 한 칸이라도 열렸으면 발견.
    private var treasureRevealed: Bool {
        for r in (center - 1)...(center + 1) {
            for c in (center - 1)...(center + 1) where inBounds(r, c) {
                if grid[r][c].isTreasure && grid[r][c].isRevealed { return true }
            }
        }
        return false
    }

    // MARK: - 열기(플러드)

    private func revealFlood(_ r: Int, _ c: Int) {
        var stack = [(r, c)]
        while let (cr, cc) = stack.popLast() {
            guard inBounds(cr, cc) else { continue }
            var cell = grid[cr][cc]
            if cell.isRevealed || cell.isMine || cell.isFlagged { continue }
            cell.isRevealed = true
            grid[cr][cc] = cell
            revealedCount += 1
            // 빈 칸(0)이면 주변까지 펼쳐 연다. 보물에서는 더 펼치지 않는다.
            if cell.adjacent == 0 && !cell.isTreasure {
                for (dr, dc) in Self.neighbors { stack.append((cr + dr, cc + dc)) }
            }
        }
    }

    /// 지뢰를 밟은 칸에 폭발 효과를 띄운다. 잠깐(0.6초) 뒤 자동으로 사라진다.
    private func emitBlast(_ r: Int, _ c: Int) {
        let b = Blast(r: r, c: c)
        blasts.append(b)
        Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 600_000_000)
            self?.blasts.removeAll { $0.id == b.id }
        }
    }

    // MARK: - 지뢰 패널티(5×5 리셋 + 재배치)

    /// 밟은 칸 주변 5×5를 닫힘으로 되돌리고, 그 안의 지뢰를 (통로·보물 제외) 다시 흩뿌린다.
    /// 방금 밟은 칸은 비워 둬서 곧바로 다시 밟지 않게 한다.
    private func penaltyReset(around r: Int, _ c: Int) {
        let radius = 2
        var region: [(Int, Int)] = []
        var mines = 0
        for dr in -radius...radius {
            for dc in -radius...radius {
                let nr = r + dr, nc = c + dc
                guard inBounds(nr, nc) else { continue }
                if grid[nr][nc].isTreasure || grid[nr][nc].onPath { continue }   // 통로·보물 보존
                if grid[nr][nc].isMine { mines += 1 }
                region.append((nr, nc))
            }
        }
        // 리셋
        for (nr, nc) in region {
            if grid[nr][nc].isRevealed { revealedCount -= 1 }
            grid[nr][nc].isMine = false
            grid[nr][nc].isRevealed = false
            grid[nr][nc].isFlagged = false
        }
        // 재배치(방금 밟은 칸 제외)
        var spots = region.filter { !($0.0 == r && $0.1 == c) }
        spots.shuffle()
        for i in 0..<min(mines, spots.count) {
            grid[spots[i].0][spots[i].1].isMine = true
        }
        recomputeAllAdjacency()
        closeDisconnectedReveals()   // 폭발로 시작점과 끊긴 '떠 있는' 열린 칸은 다시 닫는다
    }

    /// 폭발(패널티)로 닫힌 영역 때문에 시작 꼭짓점과 끊겨 버린 열린 칸들을 다시 닫는다.
    /// 시작점에서 8방향으로 이어진 열린 칸만 남기고, 끊긴 열린 칸은 빈(닫힌) 칸으로 되돌린다.
    private func closeDisconnectedReveals() {
        guard grid[startR][startC].isRevealed else { return }   // 시작점이 안 열렸으면(이론상 없음) 손대지 않음

        var reachable = Array(repeating: Array(repeating: false, count: size), count: size)
        var stack = [(startR, startC)]
        reachable[startR][startC] = true
        while let (r, c) = stack.popLast() {
            for (dr, dc) in Self.neighbors {
                let nr = r + dr, nc = c + dc
                guard inBounds(nr, nc), !reachable[nr][nc], grid[nr][nc].isRevealed else { continue }
                reachable[nr][nc] = true
                stack.append((nr, nc))
            }
        }
        for r in 0..<size {
            for c in 0..<size where grid[r][c].isRevealed && !reachable[r][c] {
                grid[r][c].isRevealed = false        // 끊긴 열린 칸 → 빈 칸으로
                revealedCount -= 1
            }
        }
    }

    // MARK: - 승리 / 타이머

    private func winGame() {
        // 보물 9칸 전체를 드러내 보물상자를 보여준다.
        for r in 0..<size {
            for c in 0..<size where grid[r][c].isTreasure {
                grid[r][c].isRevealed = true
            }
        }
        state = .won
        stopTimer()
        Haptics.notify(.success)
    }

    private func startTimer() {
        stopTimer()
        timer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                if self.state == .playing && self.elapsed < 9999 { self.elapsed += 1 }
            }
        }
    }
    private func stopTimer() { timer?.invalidate(); timer = nil }
}
