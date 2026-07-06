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
        var isGolden = false    // 변환기로 황금지뢰가 된 칸(코인 보상 + 금색 깃발 표시)
        var exploded = false    // 밟아서 터진 지뢰
        var adjacent = 0
        var isTreasure = false
        var onPath = false      // 보장된 안전 통로(지뢰 배치/재배치에서 항상 제외)
        var owner: FlagOwner?   // 이 칸을 연 사람(공유 보드: .me=내 색 / .opponent=상대 색)
    }

    let size: Int               // 홀수(정중앙 1칸 보장)
    let startR = 0
    let startC = 0
    var center: Int { size / 2 }
    private(set) var seed: UInt64 = 0   // 현재 판 시드(멀티: 양쪽이 같은 시드 → 동일 보드)

    /// 공유 보드(온라인 멀티) 여부. 켜지면 양쪽이 한 보드를 실시간 공유한다.
    private(set) var shared = false
    /// 내 출발 꼭짓점. 호스트=좌상단, 게스트=우하단(반대편).
    private(set) var myStart = (0, 0)
    /// 지뢰를 밟아 잠깐 멈춘 상태(공유 보드 패널티) — 그 사이 입력이 막힌다.
    @Published private(set) var stunned = false

    /// 내가 연 칸/밟은 지뢰를 상대에게 내보내는 훅(TreasureRaceViewModel이 연결).
    var onPushReveal: ((_ safe: [Int], _ exploded: [Int]) -> Void)?
    private var pendingSafe: [Int] = []
    private var pendingExploded: [Int] = []

    /// 새 판 시작 시 자동깃발 보유 수를 가져온다(상점 인벤토리 연결). 미주입 시 0.
    var autoFlagSupplier: () -> Int = { 0 }
    /// 자동깃발 1개를 실제로 썼을 때 호출 — 상점 인벤토리에서 영구 차감용.
    var onConsumeAutoFlag: (() -> Void)?
    /// 새 판 시작 시 변환기 보유 수를 가져온다(상점 인벤토리 연결). 미주입 시 0.
    var converterSupplier: () -> Int = { 0 }
    /// 변환기 1개를 실제로 발동했을 때 호출 — 상점 인벤토리에서 영구 차감용.
    var onConsumeConverter: (() -> Void)?
    /// 변환기로 만든 황금지뢰를 깃발로 발견했을 때 호출 — 개당 코인 보상용(보물찾기에서도 보상한다).
    var onGoldenMineFound: (() -> Void)?

    @Published private(set) var grid: [[TCell]] = []
    @Published private(set) var state: GameState = .ready
    @Published private(set) var elapsed = 0
    @Published private(set) var minesHit = 0          // 지뢰 밟은 횟수(패널티 발동 수)
    @Published private(set) var failedByMines = false  // 공유 보드에서 지뢰 상한을 넘겨 자멸했는지(패배 사유 표시용)
    /// 공유 보드(온라인 대결)에서 이 횟수만큼 지뢰를 밟으면 즉시 패배한다(막 밟고 돌진 방지).
    static let maxMineHits = 5
    @Published private(set) var revealedCount = 0
    @Published private(set) var autoFlagTickets = 0    // 자동깃발 아이템 남은 횟수(보유 인벤토리에서 채움)
    @Published private(set) var converterTickets = 0   // 변환기 아이템 남은 횟수(보유 인벤토리에서 채움)
    private var converterRemaining = 0                 // 이번 발동에 남은 변환 횟수(0이면 비활성)
    private var converterDeadline: Date?               // 활성 만료 시각(발동 + 3초)
    /// 변환기가 지금 활성인지 — 남은 변환 횟수가 있고 아직 만료 전.
    var converterActive: Bool { converterRemaining > 0 && (converterDeadline.map { Date() < $0 } ?? false) }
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

    /// 내 진행률 0~1 — 내가 연 칸 중 중앙(보물)에 가장 가까운 거리로 환산(시작 코너=0, 중앙 도달=1).
    var progress: Double { progressFor(.me) }
    /// 상대 진행률 0~1 — 상대가 연 칸 기준(공유 보드라 상대 칸이 내 보드에 그대로 보인다).
    var opponentProgress: Double { progressFor(.opponent) }

    /// 해당 소유자가 연 칸 중 중앙에 가장 가까운 거리 → 0~1. 솔로는 모든 칸이 .me라 progress가 곧 진행률.
    private func progressFor(_ owner: FlagOwner) -> Double {
        let cd = Double(center)
        let maxDist = (cd * cd * 2).squareRoot()       // 코너→중앙 거리
        guard maxDist > 0 else { return 0 }
        var minDist = maxDist
        for r in 0..<size {
            for c in 0..<size where grid[r][c].isRevealed && grid[r][c].owner == owner {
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

    /// 솔로: 시드로 한 사람 보드를 시작한다(좌상단 꼭짓점 → 중앙).
    func start(seed: UInt64) {
        shared = false
        myStart = (startR, startC)
        begin(seed: seed)
    }

    /// 온라인 멀티(공유 보드): 양쪽이 같은 시드 + 반대 꼭짓점에서 출발한다.
    /// 호스트=좌상단, 게스트=우하단. 두 꼭짓점 모두 중앙까지 안전 통로가 보장된다.
    func startShared(seed: UInt64, asHost: Bool) {
        shared = true
        myStart = asHost ? (startR, startC) : (size - 1, size - 1)
        begin(seed: seed)
    }

    private func begin(seed: UInt64) {
        self.seed = seed
        var rng = SeededGenerator(seed: seed)
        generate(using: &rng, twoStarts: shared)
        elapsed = 0
        minesHit = 0
        failedByMines = false
        revealedCount = 0
        autoFlagTickets = min(autoFlagSupplier(), GachaItem.flag.perGameCap)   // 새 판 → 보유 인벤토리에서 한 판 상한까지
        converterTickets = min(converterSupplier(), GachaItem.converter.perGameCap)  // 변환기도 한 판 상한(1)까지
        converterRemaining = 0; converterDeadline = nil
        blasts.removeAll()
        stunned = false
        pendingSafe.removeAll(); pendingExploded.removeAll()
        state = .playing
        revealFlood(myStart.0, myStart.1, owner: .me)   // 내 꼭짓점 자동 오픈
        flushPush()                                     // 공유 보드면 초기 오픈을 상대에게 전송
        startTimer()
    }

    private func generate<G: RandomNumberGenerator>(using rng: inout G, twoStarts: Bool) {
        var g = Array(repeating: Array(repeating: TCell(), count: size), count: size)
        let c = center
        // 보물은 가운데 3×3(9칸) 블록. 모두 안전(지뢰 배치에서 제외).
        for dr in -1...1 {
            for dc in -1...1 where inBounds(c + dr, c + dc) {
                g[c + dr][c + dc].isTreasure = true
            }
        }

        // 1) 안전 통로: 꼭짓점 → 중앙. 멀티는 반대 꼭짓점에서도 한 줄 더 뚫는다.
        for (r, cc) in carvePath(from: (startR, startC), to: (c, c), using: &rng) {
            g[r][cc].onPath = true
        }
        if twoStarts {
            for (r, cc) in carvePath(from: (size - 1, size - 1), to: (c, c), using: &rng) {
                g[r][cc].onPath = true
            }
        }

        // 2) 지뢰 배치: 통로·보물·시작 안전영역 제외, 중앙에 가까울수록 확률↑
        for r in 0..<size {
            for cc in 0..<size {
                if g[r][cc].onPath || g[r][cc].isTreasure { continue }
                if abs(r - startR) <= 1 && abs(cc - startC) <= 1 { continue }   // 좌상단 안전영역
                if twoStarts && abs(r - (size - 1)) <= 1 && abs(cc - (size - 1)) <= 1 { continue }   // 우하단 안전영역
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

    /// "열린 칸 근처"인지 — 클릭 가능한 프런티어.
    /// 공유 보드에선 '내가 연 칸' 옆만 확장할 수 있다(상대 영역으로 건너뛰지 못하게).
    func isFrontier(_ r: Int, _ c: Int) -> Bool {
        for (dr, dc) in Self.neighbors where inBounds(r + dr, c + dc) {
            let n = grid[r + dr][c + dc]
            if shared {
                if n.isRevealed && n.owner == .me { return true }
            } else if n.isRevealed {
                return true
            }
        }
        return false
    }

    func tap(_ r: Int, _ c: Int) {
        guard state == .playing, !stunned, inBounds(r, c) else { return }
        let cell = grid[r][c]
        guard !cell.isRevealed, !cell.isFlagged, isFrontier(r, c) else { return }

        if cell.isMine {
            minesHit += 1
            emitBlast(r, c)
            if shared {
                hitMineShared(r, c)
                checkMineLimit()   // 지뢰를 너무 많이 밟았으면 즉시 패배
            } else {
                Haptics.notify(.error)
                penaltyReset(around: r, c)
            }
            return
        }
        if shared { pendingSafe.removeAll(); pendingExploded.removeAll() }
        revealFlood(r, c, owner: .me)
        if shared { flushPush() }
        Haptics.tap()
        if treasureRevealedByMe { winGame() }
    }

    func toggleFlag(_ r: Int, _ c: Int) {
        guard state == .playing, !stunned, inBounds(r, c) else { return }
        guard !grid[r][c].isRevealed else { return }
        // 열기와 마찬가지로 '내 주변(프런티어)'에만 깃발을 꽂을 수 있다(멀리 찍기 방지).
        // 단, 이미 꽂아둔 깃발 해제는 어디서든 허용한다.
        if !grid[r][c].isFlagged {
            guard isFrontier(r, c) else { return }
        }
        grid[r][c].isFlagged.toggle()
        if grid[r][c].isFlagged { convertIfActive(r, c) }   // 변환기 활성 중이면 이 지뢰를 황금지뢰로
        Haptics.flagTap()
    }

    /// 숫자 칸 주변 8칸의 깃발을 모두 제거한다(코드로 지뢰가 터졌을 때 잘못 꽂힌 깃발 정리).
    private func clearFlagsAround(_ r: Int, _ c: Int) {
        for (dr, dc) in Self.neighbors where inBounds(r + dr, c + dc) {
            grid[r + dr][c + dc].isFlagged = false
        }
    }

    /// 자동깃발 아이템 — 열린 숫자 칸을 고르면 주변의 '닫혀 있고 깃발 없는 진짜 지뢰'에 깃발을 꽂는다.
    /// 하나라도 꽂으면 아이템 1개를 쓰고 true. 꽂을 지뢰가 없으면 소비하지 않고 false.
    /// (깃발은 로컬 표시용 — 공유 보드에서도 상대에게 동기화하지 않는다.)
    @discardableResult
    func useAutoFlag(_ r: Int, _ c: Int) -> Bool {
        guard state == .playing, !stunned, autoFlagTickets > 0, inBounds(r, c) else { return false }
        let cell = grid[r][c]
        guard cell.isRevealed, !cell.isMine, cell.adjacent > 0 else { return false }   // 열린 숫자 칸만

        var toFlag: [(Int, Int)] = []
        for (dr, dc) in Self.neighbors where inBounds(r + dr, c + dc) {
            let n = grid[r + dr][c + dc]
            if n.isMine && !n.isFlagged && !n.isRevealed { toFlag.append((r + dr, c + dc)) }
        }
        guard !toFlag.isEmpty else { return false }   // 꽂을 지뢰가 없으면 아이템을 쓰지 않는다

        autoFlagTickets -= 1
        onConsumeAutoFlag?()    // 보유 인벤토리에서도 1개 영구 차감
        for (nr, nc) in toFlag {
            grid[nr][nc].isFlagged = true
            convertIfActive(nr, nc)             // 변환기 활성 중이면 이 지뢰를 황금지뢰로
        }
        Haptics.tap()
        return true
    }

    // MARK: - 변환기(아이템)

    /// 변환기 발동 — 보유가 있으면 1개 소비하고 3초간 활성화한다(한 판 1회, 최대 5개 변환).
    /// 활성 중 깃발로 찾은 지뢰는 `convertIfActive`에서 황금지뢰로 바뀌며 개당 코인 보상을 준다.
    @discardableResult
    func useConverter() -> Bool {
        guard state == .playing, !stunned, converterTickets > 0 else { return false }
        converterTickets -= 1
        onConsumeConverter?()    // 보유 인벤토리에서도 1개 영구 차감
        converterRemaining = GameModel.converterMaxConversions
        converterDeadline = Date().addingTimeInterval(GameModel.converterDuration)
        return true
    }

    /// 변환기가 활성 중이면 방금 깃발이 꽂힌 '진짜 지뢰'를 황금지뢰로 바꾸고 코인 보상을 준다(1회 최대 5개).
    private func convertIfActive(_ r: Int, _ c: Int) {
        guard converterActive, inBounds(r, c) else { return }
        let cell = grid[r][c]
        guard cell.isMine, cell.isFlagged, !cell.isGolden else { return }
        grid[r][c].isGolden = true
        converterRemaining -= 1
        if converterRemaining == 0 { converterDeadline = nil }   // 상한 소진 → 즉시 종료
        onGoldenMineFound?()
    }

    /// 보유 자동깃발 수를 현재 인벤토리에서 다시 읽어 채운다(보드는 그대로).
    /// init이 supplier 주입 전에 새 판을 만들기 때문에, 솔로 뷰가 주입 직후 1회 호출해 동기화한다.
    func loadAutoFlagSupply() {
        autoFlagTickets = min(autoFlagSupplier(), GachaItem.flag.perGameCap)
        converterTickets = min(converterSupplier(), GachaItem.converter.perGameCap)   // 변환기도 같은 타이밍에 채운다
    }

    /// 탭 한 번 — 닫힌 칸이면 열기, 열린 숫자면 코드(주변 일괄 열기).
    func primaryTap(_ r: Int, _ c: Int) {
        guard inBounds(r, c) else { return }
        if grid[r][c].isRevealed { chord(r, c) } else { tap(r, c) }
    }

    /// 코드(chord): 열린 숫자 주변 깃발 수가 숫자와 같으면 남은 닫힌 칸을 한꺼번에 연다.
    /// (본 게임과 동일한 "숫자 탭 = 주변 일괄 열기")
    func chord(_ r: Int, _ c: Int) {
        guard state == .playing, !stunned, inBounds(r, c) else { return }
        let cell = grid[r][c]
        guard cell.isRevealed, cell.adjacent > 0 else { return }
        // 숫자 충족 = 주변의 깃발 + 이미 터진 지뢰 합. (예: 3 주변에 터진 폭탄 1 + 깃발 2 → 열림)
        var satisfied = 0
        var covered: [(Int, Int)] = []
        for (dr, dc) in Self.neighbors where inBounds(r + dr, c + dc) {
            let n = grid[r + dr][c + dc]
            if n.isFlagged || n.exploded { satisfied += 1 }
            else if !n.isRevealed { covered.append((r + dr, c + dc)) }
        }
        guard satisfied == cell.adjacent, !covered.isEmpty else { return }
        if shared { pendingSafe.removeAll(); pendingExploded.removeAll() }
        var hitMine = false
        for (nr, nc) in covered {
            if grid[nr][nc].isMine {
                minesHit += 1; hitMine = true
                emitBlast(nr, nc)
                if shared { markExplodedShared(nr, nc) } else { penaltyReset(around: nr, nc) }
            } else {
                revealFlood(nr, nc, owner: .me)
            }
        }
        // 깃발을 잘못 꽂아 지뢰가 터졌으면, 이 숫자 주변 깃발을 모두 떼어 다시 표시할 수 있게 한다.
        if hitMine { clearFlagsAround(r, c) }
        if shared {
            flushPush()
            if hitMine { applyStun() } else { Haptics.tap() }
        } else {
            if hitMine { Haptics.notify(.error) } else { Haptics.tap() }
        }
        if state == .playing && treasureRevealedByMe { winGame() }
        else if shared && hitMine { checkMineLimit() }   // 보물 도달이 우선, 못 했으면 지뢰 상한 검사
    }

    /// 내가 보물(3×3) 한 칸이라도 열었으면 내 승리.
    private var treasureRevealedByMe: Bool {
        for r in (center - 1)...(center + 1) {
            for c in (center - 1)...(center + 1) where inBounds(r, c) {
                if grid[r][c].isTreasure && grid[r][c].isRevealed && grid[r][c].owner == .me { return true }
            }
        }
        return false
    }

    // MARK: - 열기(플러드)

    private func revealFlood(_ r: Int, _ c: Int, owner: FlagOwner) {
        var stack = [(r, c)]
        while let (cr, cc) = stack.popLast() {
            guard inBounds(cr, cc) else { continue }
            var cell = grid[cr][cc]
            if cell.isRevealed || cell.isMine || cell.isFlagged { continue }
            cell.isRevealed = true
            cell.owner = owner
            grid[cr][cc] = cell
            revealedCount += 1
            if shared && owner == .me { pendingSafe.append(cr * size + cc) }   // 상대에게 보낼 칸
            // 빈 칸(0)이면 주변까지 펼쳐 연다. 보물에서는 더 펼치지 않는다.
            if cell.adjacent == 0 && !cell.isTreasure {
                for (dr, dc) in Self.neighbors { stack.append((cr + dr, cc + dc)) }
            }
        }
    }

    // MARK: - 공유 보드(온라인 멀티)

    /// 공유 보드에서 지뢰를 밟음 — 죽지 않고 그 칸을 '터진' 채 드러내 양쪽에 알리고, 잠깐 멈춘다(스턴).
    private func hitMineShared(_ r: Int, _ c: Int) {
        pendingSafe.removeAll(); pendingExploded.removeAll()
        markExplodedShared(r, c)
        flushPush()
        applyStun()
    }

    private func markExplodedShared(_ r: Int, _ c: Int) {
        grid[r][c].isRevealed = true
        grid[r][c].exploded = true
        grid[r][c].owner = .me
        pendingExploded.append(r * size + c)
    }

    /// 공유 보드에서 지뢰를 상한(`maxMineHits`)만큼 밟으면 그 자리에서 패배 처리한다.
    /// 막 밟고 돌진하는 플레이를 막기 위한 규칙 — 솔로(비공유)에는 적용하지 않는다.
    private func checkMineLimit() {
        guard shared, state == .playing, minesHit >= Self.maxMineHits else { return }
        failedByMines = true
        state = .lost
        stopTimer()
        Haptics.notify(.error)
    }

    /// 지뢰를 밟으면 1.5초간 입력이 막힌다(공유 보드 패널티). 그 사이 상대가 앞서 간다.
    private func applyStun() {
        Haptics.notify(.error)
        stunned = true
        Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 1_500_000_000)
            self?.stunned = false
        }
    }

    /// 이번 동작에서 내가 새로 연 칸/터뜨린 지뢰를 상대에게 한 번에 내보낸다.
    private func flushPush() {
        guard shared, !pendingSafe.isEmpty || !pendingExploded.isEmpty else { return }
        onPushReveal?(pendingSafe, pendingExploded)
        pendingSafe.removeAll(); pendingExploded.removeAll()
    }

    /// 상대(공유 보드)가 연 칸/터뜨린 지뢰를 내 보드에 상대 색으로 반영한다.
    /// 상대가 보물 칸을 먼저 열면 내가 패배한다.
    func applyRemote(_ s: SharedBoardState) {
        guard shared else { return }
        var oppHitTreasure = false
        for idx in s.revealed {
            let r = idx / size, c = idx % size
            guard inBounds(r, c), !grid[r][c].isRevealed else { continue }   // 내가 이미 연 칸은 그대로
            grid[r][c].isRevealed = true
            grid[r][c].owner = .opponent
            grid[r][c].isFlagged = false
            revealedCount += 1
            if grid[r][c].isTreasure { oppHitTreasure = true }
        }
        for idx in s.exploded {
            let r = idx / size, c = idx % size
            guard inBounds(r, c), !grid[r][c].isRevealed else { continue }
            grid[r][c].isRevealed = true
            grid[r][c].exploded = true
            grid[r][c].owner = .opponent
        }
        if oppHitTreasure && state == .playing {
            state = .lost      // 상대가 먼저 보물 도달 → 패배
            stopTimer()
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
        // 보물 9칸 전체를 드러내 보물상자를 보여준다(내가 찾은 것이므로 내 색).
        for r in 0..<size {
            for c in 0..<size where grid[r][c].isTreasure {
                grid[r][c].isRevealed = true
                grid[r][c].owner = .me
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
