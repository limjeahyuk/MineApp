import SwiftUI
import Combine

/// "너에게 닿기를" — 협동 멀티. 80×80 한 보드에서 서로 멀리(≥30칸) 떨어진 두 사람이
/// 각자 자기 땅 주변만 파 들어가다가, **두 사람이 연 안전칸이 상하좌우(4방향)로 맞닿으면**
/// (= 사이에 지뢰 없이 숫자와 숫자가 직접 연결) 둘 다 성공. 만나기까지 걸린 시간이 공동 기록.
///
/// 보물찾기(TreasureModel)와 공유하는 뼈대:
/// - 같은 시드 → 양쪽 동일 보드 / "내가 연 칸 옆"만 확장(isFrontier) / 칸 단위 실시간 동기화
/// 다른 점:
/// - 중앙 보물 없음. 승리 = "두 사람이 연 안전칸이 4방향 인접". 4방향 인접은 사이에 낄 칸이
///   없으므로 "중간에 지뢰가 끼면 안 만남" 규칙이 구조적으로 보장된다.
/// - 안개(fog): 내가 연 칸 기준 체비셰프 거리 fogRadius(3) 안만 보이고 그 밖은 구름.
///   상대 칸/깃발이 내 안개 안에 들어오면 보임 → "근처에 누가 왔다"를 알아챈다.
/// - 지뢰를 밟으면 1.5초 기절 + 파트너의 깃발 1개를 무작위로 제거(닫힌 칸 복귀).
/// - 확성기 칸 5개: 도달하면 파트너 화면에 "여기서 울렸다" 방향 화살표를 잠깐 띄운다(보드에 박힌 고정 위치).
/// - 확성기 아이템(상점 인벤토리): 원할 때 버튼으로 발동해 **내가 가장 최근에 연 칸**을 파트너에게 핑한다.
///   보드 칸 확성기와 같은 핑 인프라(onMegaphone)를 쓰지만 트리거가 "버튼"이고 협동 모드 전용이다.
@MainActor
final class TouchModel: ObservableObject {

    struct TCell {
        var isMine = false
        var isRevealed = false
        var isFlagged = false       // 내 깃발(로컬)
        var isGolden = false        // 변환기로 황금지뢰가 된 칸(코인 보상 + 금색 깃발 표시)
        var oppFlagged = false      // 상대 깃발(동기화 — 안개 안에서만 보이는 "근처" 신호)
        var exploded = false        // 밟아서 터진 지뢰
        var adjacent = 0
        var onPath = false          // 두 시작점을 잇는 보장 안전통로(지뢰 배치에서 제외)
        var isMegaphone = false     // 확성기 칸
        var owner: FlagOwner?       // 이 칸을 연 사람(.me / .opponent)
    }

    let size: Int
    let fogRadius = 3               // 내가 연 칸 기준 이 거리(체비셰프)까지 보인다
    let minSeparation = 30          // 두 시작점은 최소 이만큼 떨어진다
    static let megaphoneCount = 5
    private(set) var seed: UInt64 = 0

    private(set) var myStart = (0, 0)
    private(set) var oppStart = (0, 0)
    private(set) var megaphones: [(Int, Int)] = []   // 확성기 위치(시드에서 결정, 양쪽 동일)

    /// 지뢰를 밟아 잠깐 멈춘 상태 — 그 사이 입력이 막힌다.
    @Published private(set) var stunned = false

    // MARK: 동기화 훅 (TouchRaceViewModel이 MatchService에 연결)
    /// 내가 연 칸/터뜨린 지뢰를 상대에게 내보낸다.
    var onPushReveal: ((_ safe: [Int], _ exploded: [Int]) -> Void)?
    /// 내 깃발을 꽂거나(set=true) 뺀다(set=false) — 상대 안개에 "근처" 신호로 보인다.
    var onPushFlag: ((_ index: Int, _ set: Bool) -> Void)?
    /// 내가 지뢰를 밟음 → 파트너의 깃발 1개를 무작위로 제거하도록 요청한다.
    var onMineHitPenalty: (() -> Void)?
    /// 내가 확성기에 도달 → 파트너에게 그 위치(셀 인덱스)를 핑으로 알린다.
    var onMegaphone: ((_ index: Int) -> Void)?

    /// 새 판 시작 시 자동깃발 보유 수를 가져온다(상점 인벤토리 연결). 미주입 시 0.
    var autoFlagSupplier: () -> Int = { 0 }
    /// 자동깃발 1개를 실제로 썼을 때 호출 — 상점 인벤토리에서 영구 차감용.
    var onConsumeAutoFlag: (() -> Void)?
    /// 새 판 시작 시 확성기 보유 수를 가져온다(상점 인벤토리 연결). 미주입 시 0.
    var megaphoneSupplier: () -> Int = { 0 }
    /// 확성기 1개를 실제로 썼을 때 호출 — 상점 인벤토리에서 영구 차감용.
    var onConsumeMegaphone: (() -> Void)?
    /// 새 판 시작 시 변환기 보유 수를 가져온다(상점 인벤토리 연결). 미주입 시 0.
    var converterSupplier: () -> Int = { 0 }
    /// 변환기 1개를 실제로 발동했을 때 호출 — 상점 인벤토리에서 영구 차감용.
    var onConsumeConverter: (() -> Void)?
    /// 변환기로 만든 황금지뢰를 깃발로 발견했을 때 호출 — 개당 코인 보상용(협동에서도 보상한다).
    var onGoldenMineFound: (() -> Void)?

    private var pendingSafe: [Int] = []
    private var pendingExploded: [Int] = []
    private var pendingMegaphones: [Int] = []

    @Published private(set) var grid: [[TCell]] = []
    @Published private(set) var visible: [[Bool]] = []   // 안개 마스크: true면 보임(한 번 보면 계속 보임)
    @Published private(set) var state: GameState = .ready
    @Published private(set) var elapsed = 0
    @Published private(set) var minesHit = 0
    @Published private(set) var revealedCount = 0
    @Published private(set) var autoFlagTickets = 0   // 자동깃발 아이템 남은 횟수(보유 인벤토리에서 채움)
    @Published private(set) var megaphoneTickets = 0  // 확성기 아이템 남은 횟수(보유 인벤토리에서 채움)
    @Published private(set) var converterTickets = 0  // 변환기 아이템 남은 횟수(보유 인벤토리에서 채움)
    private var converterRemaining = 0                // 이번 발동에 남은 변환 횟수(0이면 비활성)
    private var converterDeadline: Date?              // 활성 만료 시각(발동 + 3초)
    /// 변환기가 지금 활성인지 — 남은 변환 횟수가 있고 아직 만료 전.
    var converterActive: Bool { converterRemaining > 0 && (converterDeadline.map { Date() < $0 } ?? false) }
    @Published private(set) var blasts: [Blast] = []

    /// 내가 가장 최근에 연(또는 코드한) 칸 = 확성기 아이템이 파트너에게 알리는 "내 현재 위치".
    /// 새 판에선 내 시작점으로 둔다(아직 아무것도 안 열었어도 위치를 알릴 수 있게).
    private(set) var lastOpened = (0, 0)

    /// 두 사람이 처음 맞닿은 칸(끝난 뒤 "보드 보기" 복기에서 만남 지점을 강조·이동하는 데 쓴다).
    /// 만나기 전이나 새 판에선 nil.
    private(set) var meetPoint: (Int, Int)?

    struct Blast: Identifiable, Equatable { let id = UUID(); let r: Int; let c: Int }

    private var timer: Timer?
    private static let neighbors  = [(-1,-1),(-1,0),(-1,1),(0,-1),(0,1),(1,-1),(1,0),(1,1)]
    private static let neighbors4 = [(-1,0),(1,0),(0,-1),(0,1)]

    init(size: Int = 80) {
        self.size = max(40, size)
        // 미리보기/셀프테스트용 기본 보드(실제 매치는 startShared로 다시 시작).
        startShared(seed: UInt64(UInt32.random(in: 0...UInt32.max)), asHost: true)
    }

    deinit { timer?.invalidate() }

    func inBounds(_ r: Int, _ c: Int) -> Bool { r >= 0 && r < size && c >= 0 && c < size }
    func isVisible(_ r: Int, _ c: Int) -> Bool { inBounds(r, c) && visible[r][c] }
    var won: Bool { state == .won }
    /// 진행 표시용 대략값(내가 연 칸 비율). 만남이 승리라 정밀한 의미는 없다.
    var progress: Double { min(1, Double(revealedCount) / (Double(size * size) * 0.25)) }

    // MARK: - 시작 / 생성

    /// 온라인 협동: 양쪽이 같은 시드로 동일 보드를 만들고, 시드에서 정한 두 시작점 중
    /// 호스트=A, 게스트=B에서 출발한다(보드 자체는 역할과 무관하게 동일).
    func startShared(seed: UInt64, asHost: Bool) {
        self.seed = seed
        var rng = SeededGenerator(seed: seed)
        let (a, b) = pickStarts(using: &rng)        // 같은 시퀀스 → 양쪽 동일
        myStart  = asHost ? a : b
        oppStart = asHost ? b : a
        generate(starts: (a, b), using: &rng)
        elapsed = 0; minesHit = 0; revealedCount = 0
        autoFlagTickets = min(autoFlagSupplier(), GachaItem.flag.perGameCap)   // 새 판 → 보유 인벤토리에서 한 판 상한까지
        megaphoneTickets = min(megaphoneSupplier(), GachaItem.megaphone.perGameCap) // 새 판 → 보유 인벤토리에서 한 판 상한까지
        converterTickets = min(converterSupplier(), GachaItem.converter.perGameCap)  // 변환기도 한 판 상한(1)까지
        converterRemaining = 0; converterDeadline = nil
        lastOpened = myStart                   // 아직 손수 연 칸이 없으면 내 시작점이 "내 위치"
        meetPoint = nil                        // 새 판 → 이전 만남 지점 비우기
        blasts.removeAll(); stunned = false
        pendingSafe.removeAll(); pendingExploded.removeAll(); pendingMegaphones.removeAll()
        state = .playing
        revealFlood(myStart.0, myStart.1, owner: .me)   // 내 시작점 자동 오픈
        flushPush()                                     // 초기 오픈을 상대에게 전송
        startTimer()
    }

    /// 시드에서 두 시작점을 결정적으로 뽑는다(거리 ≥ minSeparation, 체비셰프).
    private func pickStarts<G: RandomNumberGenerator>(using rng: inout G) -> ((Int, Int), (Int, Int)) {
        let m = 4
        var a = (m, m), b = (size - 1 - m, size - 1 - m)
        for _ in 0..<200 {
            a = (Int.random(in: m..<size - m, using: &rng), Int.random(in: m..<size - m, using: &rng))
            b = (Int.random(in: m..<size - m, using: &rng), Int.random(in: m..<size - m, using: &rng))
            if max(abs(a.0 - b.0), abs(a.1 - b.1)) >= minSeparation { return (a, b) }
        }
        return (a, b)   // 폴백(이론상 도달 안 함)
    }

    private func generate<G: RandomNumberGenerator>(starts: ((Int, Int), (Int, Int)), using rng: inout G) {
        var g = Array(repeating: Array(repeating: TCell(), count: size), count: size)
        let (a, b) = starts

        // 1) 두 시작점을 잇는 보장 안전통로 — 안 보이지만 지뢰가 없어 결국 길이 된다(못 만나는 판 방지).
        for (r, c) in carvePath(from: a, to: b, using: &rng) { g[r][c].onPath = true }

        // 2) 지뢰 배치: 통로·시작 안전영역 제외, 균일 밀도.
        for r in 0..<size {
            for c in 0..<size {
                if g[r][c].onPath { continue }
                if inSafeZone(r, c, around: a) || inSafeZone(r, c, around: b) { continue }
                if Double.random(in: 0..<1, using: &rng) < 0.18 { g[r][c].isMine = true }
            }
        }
        grid = g
        recomputeAllAdjacency()

        // 3) 확성기 5개 — 안전칸(시작 안전영역 제외) 중 무작위.
        megaphones.removeAll()
        var safeSpots: [(Int, Int)] = []
        for r in 0..<size {
            for c in 0..<size where !grid[r][c].isMine
                && !inSafeZone(r, c, around: a) && !inSafeZone(r, c, around: b) {
                safeSpots.append((r, c))
            }
        }
        safeSpots.shuffle(using: &rng)
        for (r, c) in safeSpots.prefix(Self.megaphoneCount) {
            grid[r][c].isMegaphone = true
            megaphones.append((r, c))
        }

        visible = Array(repeating: Array(repeating: false, count: size), count: size)
    }

    private func inSafeZone(_ r: Int, _ c: Int, around p: (Int, Int)) -> Bool {
        abs(r - p.0) <= 1 && abs(c - p.1) <= 1
    }

    /// 시작점 A→B를 잇는 8방향 연결 경로(목표 방향 우선 + 약간의 지그재그). 항상 B에 도달.
    private func carvePath<G: RandomNumberGenerator>(from: (Int, Int), to: (Int, Int), using rng: inout G) -> [(Int, Int)] {
        var path: [(Int, Int)] = [from]
        var (r, c) = from
        let (tr, tc) = to
        var guardCount = 0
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

    /// 클릭 가능한 프런티어 = "내가 연 칸" 옆(상대 영역으로 건너뛰지 못하게).
    func isFrontier(_ r: Int, _ c: Int) -> Bool {
        for (dr, dc) in Self.neighbors where inBounds(r + dr, c + dc) {
            let n = grid[r + dr][c + dc]
            if n.isRevealed && n.owner == .me { return true }
        }
        return false
    }

    /// 탭 한 번 — 닫힌 칸이면 열기, 열린 숫자면 코드(주변 일괄 열기).
    func primaryTap(_ r: Int, _ c: Int) {
        guard inBounds(r, c) else { return }
        if grid[r][c].isRevealed { chord(r, c) } else { tap(r, c) }
    }

    func tap(_ r: Int, _ c: Int) {
        guard state == .playing, !stunned, inBounds(r, c) else { return }
        let cell = grid[r][c]
        guard !cell.isRevealed, !cell.isFlagged, isFrontier(r, c) else { return }

        if cell.isMine {
            minesHit += 1
            emitBlast(r, c)
            hitMine(r, c)
            return
        }
        lastOpened = (r, c)   // 확성기가 가리킬 "내 현재 위치"를 방금 연 칸으로 갱신
        pendingSafe.removeAll(); pendingExploded.removeAll(); pendingMegaphones.removeAll()
        let met = revealFlood(r, c, owner: .me)
        flushPush(); flushMegaphones()
        Haptics.tap()
        if met { meetWin() }
    }

    /// 코드(chord): 열린 숫자 주변 깃발/터진지뢰 수가 숫자와 같으면 남은 닫힌 칸을 한꺼번에 연다.
    func chord(_ r: Int, _ c: Int) {
        guard state == .playing, !stunned, inBounds(r, c) else { return }
        let cell = grid[r][c]
        guard cell.isRevealed, cell.adjacent > 0 else { return }
        var satisfied = 0
        var covered: [(Int, Int)] = []
        for (dr, dc) in Self.neighbors where inBounds(r + dr, c + dc) {
            let n = grid[r + dr][c + dc]
            if n.isFlagged || n.exploded { satisfied += 1 }
            else if !n.isRevealed { covered.append((r + dr, c + dc)) }
        }
        guard satisfied == cell.adjacent, !covered.isEmpty else { return }
        lastOpened = (r, c)   // 코드한 숫자칸을 "내 현재 위치"로 갱신
        pendingSafe.removeAll(); pendingExploded.removeAll(); pendingMegaphones.removeAll()
        var hitMineFlag = false
        var met = false
        for (nr, nc) in covered {
            if grid[nr][nc].isMine {
                minesHit += 1; hitMineFlag = true
                emitBlast(nr, nc)
                markExploded(nr, nc)
            } else if revealFlood(nr, nc, owner: .me) {
                met = true
            }
        }
        flushPush(); flushMegaphones()
        if hitMineFlag {
            onMineHitPenalty?()   // 코드 한 번에 여러 지뢰여도 페널티는 1회
            applyStun()
        } else {
            Haptics.tap()
        }
        if met { meetWin() }
    }

    func toggleFlag(_ r: Int, _ c: Int) {
        guard state == .playing, inBounds(r, c) else { return }
        guard !grid[r][c].isRevealed else { return }
        grid[r][c].isFlagged.toggle()
        onPushFlag?(r * size + c, grid[r][c].isFlagged)
        if grid[r][c].isFlagged { convertIfActive(r, c) }   // 변환기 활성 중이면 이 지뢰를 황금지뢰로
        Haptics.flagTap()
    }

    /// 파트너가 지뢰를 밟아 내 깃발 1개가 무작위로 떨어진다(닫힌 칸 복귀 + 동기화 해제).
    func dropRandomFlag() {
        var flagged: [(Int, Int)] = []
        for r in 0..<size {
            for c in 0..<size where grid[r][c].isFlagged { flagged.append((r, c)) }
        }
        guard let pick = flagged.randomElement() else { return }
        grid[pick.0][pick.1].isFlagged = false
        onPushFlag?(pick.0 * size + pick.1, false)
        Haptics.notify(.warning)
    }

    // MARK: - 자동깃발(아이템)

    /// 자동깃발 — 열린 숫자 칸을 고르면 주변의 '닫혀 있고 깃발 없는 진짜 지뢰'에 깃발을 꽂는다.
    /// 협동 보드라 꽂은 깃발은 일반 깃발처럼 파트너 안개에 동기화된다(= "여기 지뢰" 신호로 도움).
    /// 하나라도 꽂으면 티켓 1개를 쓰고 true. 꽂을 지뢰가 없으면 소비하지 않고 false.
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
        guard !toFlag.isEmpty else { return false }   // 꽂을 지뢰가 없으면 티켓을 쓰지 않는다

        autoFlagTickets -= 1
        onConsumeAutoFlag?()    // 보유 인벤토리에서도 1개 영구 차감
        for (nr, nc) in toFlag {
            grid[nr][nc].isFlagged = true
            convertIfActive(nr, nc)             // 변환기 활성 중이면 이 지뢰를 황금지뢰로
            onPushFlag?(nr * size + nc, true)   // 파트너 안개에 "여기 지뢰" 신호로 동기화
        }
        Haptics.tap()
        return true
    }

    // MARK: - 변환기(아이템)

    /// 변환기 발동 — 보유가 있으면 1개 소비하고 3초간 활성화한다(한 판 1회, 최대 5개 변환).
    /// 활성 중 내 깃발이 꽂힌 지뢰는 `convertIfActive`에서 황금지뢰로 바뀌며 개당 코인 보상을 준다.
    @discardableResult
    func useConverter() -> Bool {
        guard state == .playing, !stunned, converterTickets > 0 else { return false }
        converterTickets -= 1
        onConsumeConverter?()    // 보유 인벤토리에서도 1개 영구 차감
        converterRemaining = GameModel.converterMaxConversions
        converterDeadline = Date().addingTimeInterval(GameModel.converterDuration)
        return true
    }

    /// 변환기가 활성 중이면 방금 내 깃발이 꽂힌 '진짜 지뢰'를 황금지뢰로 바꾸고 코인 보상을 준다(1회 최대 5개).
    private func convertIfActive(_ r: Int, _ c: Int) {
        guard converterActive, inBounds(r, c) else { return }
        let cell = grid[r][c]
        guard cell.isMine, cell.isFlagged, !cell.isGolden else { return }
        grid[r][c].isGolden = true
        converterRemaining -= 1
        if converterRemaining == 0 { converterDeadline = nil }   // 상한 소진 → 즉시 종료
        onGoldenMineFound?()
    }

    // MARK: - 확성기(아이템)

    /// 확성기 — 내가 가장 최근에 연 칸(lastOpened) 위치를 파트너에게 핑으로 알린다("나 여기 있어").
    /// 보드 칸 확성기와 같은 onMegaphone 인프라를 쓰지만 트리거가 버튼이라 위치 선택이 필요 없다.
    /// 보유 티켓이 있을 때만 발동하고, 발동하면 티켓 1개를 쓰고 true. 없으면 소비하지 않고 false.
    @discardableResult
    func useMegaphone() -> Bool {
        guard state == .playing, !stunned, megaphoneTickets > 0 else { return false }
        megaphoneTickets -= 1
        onConsumeMegaphone?()                          // 보유 인벤토리에서도 1개 영구 차감
        onMegaphone?(lastOpened.0 * size + lastOpened.1)   // 파트너 화면에 방향 화살표 핑
        Haptics.tap()
        return true
    }

    // MARK: - 열기(플러드) / 만남

    /// (r,c)부터 내 칸으로 플러드해서 연다. 새로 연 칸 중 하나라도 상대 칸과 4방향으로 붙으면 true.
    @discardableResult
    private func revealFlood(_ r: Int, _ c: Int, owner: FlagOwner) -> Bool {
        var stack = [(r, c)]
        var newly: [(Int, Int)] = []
        while let (cr, cc) = stack.popLast() {
            guard inBounds(cr, cc) else { continue }
            var cell = grid[cr][cc]
            if cell.isRevealed || cell.isMine || cell.isFlagged { continue }
            cell.isRevealed = true
            cell.owner = owner
            cell.isFlagged = false
            grid[cr][cc] = cell
            revealedCount += 1
            newly.append((cr, cc))
            if owner == .me {
                pendingSafe.append(cr * size + cc)
                markVisible(around: cr, cc)
                if cell.isMegaphone { pendingMegaphones.append(cr * size + cc) }
            }
            if cell.adjacent == 0 {
                for (dr, dc) in Self.neighbors { stack.append((cr + dr, cc + dc)) }
            }
        }
        for (rr, cc) in newly where checkMeet(rr, cc) { meetPoint = (rr, cc); return true }
        return false
    }

    /// (r,c)의 안전칸이 반대편 소유자의 안전칸과 상하좌우로 붙어 있나(= 만남).
    private func checkMeet(_ r: Int, _ c: Int) -> Bool {
        let cell = grid[r][c]
        guard cell.isRevealed, !cell.exploded, let owner = cell.owner else { return false }
        let other: FlagOwner = (owner == .me) ? .opponent : .me
        for (dr, dc) in Self.neighbors4 {
            let nr = r + dr, nc = c + dc
            guard inBounds(nr, nc) else { continue }
            let n = grid[nr][nc]
            if n.isRevealed, !n.exploded, n.owner == other { return true }
        }
        return false
    }

    private func markExploded(_ r: Int, _ c: Int) {
        grid[r][c].isRevealed = true
        grid[r][c].exploded = true
        grid[r][c].owner = .me
        grid[r][c].isFlagged = false
        pendingExploded.append(r * size + c)
        markVisible(around: r, c)
    }

    /// 지뢰를 밟음 — 죽지 않고 그 칸을 '터진' 채 드러내고, 파트너 깃발 1개 제거 요청 + 기절.
    private func hitMine(_ r: Int, _ c: Int) {
        pendingSafe.removeAll(); pendingExploded.removeAll()
        markExploded(r, c)
        flushPush()
        onMineHitPenalty?()
        applyStun()
    }

    private func markVisible(around r: Int, _ c: Int) {
        for dr in -fogRadius...fogRadius {
            for dc in -fogRadius...fogRadius {
                let nr = r + dr, nc = c + dc
                if inBounds(nr, nc) { visible[nr][nc] = true }
            }
        }
    }

    // MARK: - 동기화(상대 → 나)

    /// 상대가 연 칸/터뜨린 지뢰/깃발을 내 보드에 반영한다.
    /// 새로 들어온 상대 안전칸이 내 안전칸과 4방향으로 붙으면 만남(둘 다 승리).
    func applyRemote(_ s: SharedBoardState) {
        var newlyOpp: [(Int, Int)] = []
        for idx in s.revealed {
            let r = idx / size, c = idx % size
            guard inBounds(r, c), !grid[r][c].isRevealed else { continue }
            grid[r][c].isRevealed = true
            grid[r][c].owner = .opponent
            grid[r][c].isFlagged = false
            revealedCount += 1
            newlyOpp.append((r, c))
        }
        for idx in s.exploded {
            let r = idx / size, c = idx % size
            guard inBounds(r, c), !grid[r][c].isRevealed else { continue }
            grid[r][c].isRevealed = true
            grid[r][c].exploded = true
            grid[r][c].owner = .opponent
        }
        reconcileOppFlags(s.oppFlags)
        for (r, c) in newlyOpp where checkMeet(r, c) { meetPoint = (r, c); meetWin(); break }
    }

    /// 상대 깃발 집합을 통째로 맞춘다(안개 안에서만 렌더 → "근처" 신호).
    private func reconcileOppFlags(_ flags: [Int]) {
        let set = Set(flags)
        for r in 0..<size {
            for c in 0..<size {
                let want = set.contains(r * size + c)
                if grid[r][c].oppFlagged != want { grid[r][c].oppFlagged = want }
            }
        }
    }

    // MARK: - 푸시(나 → 상대)

    private func flushPush() {
        guard !pendingSafe.isEmpty || !pendingExploded.isEmpty else { return }
        onPushReveal?(pendingSafe, pendingExploded)
        pendingSafe.removeAll(); pendingExploded.removeAll()
    }

    private func flushMegaphones() {
        guard !pendingMegaphones.isEmpty else { return }
        for idx in pendingMegaphones { onMegaphone?(idx) }
        pendingMegaphones.removeAll()
    }

    // MARK: - 효과 / 승리 / 타이머

    private func applyStun() {
        Haptics.notify(.error)
        stunned = true
        Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 1_500_000_000)
            self?.stunned = false
        }
    }

    private func emitBlast(_ r: Int, _ c: Int) {
        let b = Blast(r: r, c: c)
        blasts.append(b)
        Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 600_000_000)
            self?.blasts.removeAll { $0.id == b.id }
        }
    }

    private func meetWin() {
        guard state == .playing else { return }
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
