import SwiftUI

// MARK: - 연습 보드 스크립트

/// 연습 보드 좌표.
struct PPos: Hashable { let r: Int; let c: Int }

/// 한 단계에서 해야 할 행동 — 이 행동을 해야 다음 단계로 넘어간다.
enum PAction: Equatable {
    case tap(PPos)      // 칸 열기 (지뢰면 일부러 밟아보기)
    case flagMode       // 깃발 모드 켜기
    case flag(PPos)     // 깃발 꽂기
    case chord(PPos)    // 숫자 탭 = 주변 일괄 열기
    case info           // 읽고 [다음]
}

struct PStep {
    let action: PAction
    let title: String
    let detail: String
    var hint: PPos? = nil   // 근거가 되는 칸(점선 표시)
}

/// 모드별 연습 보드 — 고정 보드 + 단계 목록. 규칙 차이(안개·프런티어·보물·파트너)는 옵션으로 켠다.
struct PracticeScript {
    let emoji: String
    let title: String
    let rows: Int
    let cols: Int
    let mines: Set<PPos>
    var startOpen: PPos? = nil          // 처음부터 열려 있는 내 출발점(보물찾기·닿기)
    var treasure: PPos? = nil           // 가운데 보물 — 열면 그 너머로 펼쳐지지 않는다
    var partnerStart: PPos? = nil       // 파트너가 이미 열어둔 영역의 출발점
    var partnerFlags: Set<PPos> = []    // 파트너 깃발(주황)
    var megaphones: Set<PPos> = []      // 확성기 칸
    var frontierOnly = false            // 내가 연 칸 옆만 열 수 있음(금색 테두리)
    var fogRadius: Int? = nil           // 안개 — 내가 연 칸 기준 이 거리까지만 보임
    var mineResetRadius: Int? = nil     // 지뢰를 밟으면 주변이 도로 닫힘(보물찾기)
    let steps: [PStep]
}

// MARK: - 연습 보드 화면

/// 연습 보드에서 단계별로 반짝이는 칸/버튼만 눌러보며 규칙을 익힌다.
struct PracticeView: View {
    let script: PracticeScript
    /// 마지막 단계 버튼 문구 — 첫 진입이면 "실전 시작하기", ? 버튼이면 "닫기".
    let finishTitle: String
    let onFinish: () -> Void

    @State private var grid: [[Cell]]
    @State private var partner: Set<PPos> = []
    @State private var stepIndex = 0
    @State private var flagMode = false
    @State private var busy = false     // 지뢰 폭발 연출 중 입력 막기
    @State private var pulse = false

    init(script: PracticeScript, finishTitle: String, onFinish: @escaping () -> Void) {
        self.script = script
        self.finishTitle = finishTitle
        self.onFinish = onFinish
        _grid = State(initialValue: Self.makeGrid(script, mines: script.mines))
    }

    private let gold = Color(red: 0.95, green: 0.78, blue: 0.30)
    private let flagRed = Color(red: 0.90, green: 0.30, blue: 0.24)
    private let partnerColor = Color(red: 0.95, green: 0.45, blue: 0.30)
    private let fogColor = Color(red: 0.58, green: 0.63, blue: 0.72)

    private var step: PStep { script.steps[stepIndex] }
    private var isLast: Bool { stepIndex == script.steps.count - 1 }
    private var usesFlags: Bool {
        script.steps.contains { if case .flagMode = $0.action { return true }; return false }
    }
    private var cellSize: CGSize {
        let s = min(50, 340 / CGFloat(script.cols))
        return CGSize(width: s, height: s)
    }

    var body: some View {
        VStack(spacing: 18) {
            HStack {
                Text("\(script.emoji) \(script.title) 연습")
                    .font(.system(size: 18, weight: .heavy, design: .rounded))
                    .foregroundColor(Theme.text)
                Spacer()
                if !isLast {
                    Button("건너뛰기", action: onFinish)
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundColor(Theme.textSecondary)
                }
            }

            instructionCard

            if usesFlags {
                flagButton.overlay(ring(active: step.action == .flagMode, radius: 12))
            }

            board

            if step.action == .info {
                Button(action: next) {
                    Text(isLast ? finishTitle : "다음")
                        .font(.system(size: 16, weight: .bold))
                        .foregroundColor(.black)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 14)
                        .background(RoundedRectangle(cornerRadius: 14).fill(gold))
                }
                .transition(.opacity)
            }
            Spacer(minLength: 0)
        }
        .padding(20)
        .frame(maxWidth: 460)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Theme.bg.ignoresSafeArea())
        .animation(.easeInOut(duration: 0.25), value: stepIndex)
        .onAppear {
            if let s = script.startOpen { flood(s) }
            if let p = script.partnerStart { floodPartner(p) }
            withAnimation(.easeInOut(duration: 0.7).repeatForever(autoreverses: true)) { pulse = true }
        }
    }

    // MARK: 안내

    private var instructionCard: some View {
        HStack(alignment: .top, spacing: 12) {
            Text(isLast ? "✓" : "\(stepIndex + 1)")
                .font(.system(size: 15, weight: .heavy, design: .rounded))
                .foregroundColor(.black)
                .frame(width: 30, height: 30)
                .background(Circle().fill(gold))
            VStack(alignment: .leading, spacing: 4) {
                Text(step.title)
                    .font(.system(size: 17, weight: .bold))
                    .foregroundColor(Theme.text)
                Text(step.detail)
                    .font(.system(size: 14))
                    .foregroundColor(Theme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        // 안내 길이(2~4줄)가 달라도 보드가 위아래로 밀리지 않게 높이를 고정한다.
        .frame(maxWidth: .infinity, minHeight: 80, alignment: .topLeading)
        .padding(16)
        .background(RoundedRectangle(cornerRadius: 16).fill(Theme.fill))
        .id(stepIndex)
        .transition(.opacity)
    }

    // MARK: 보드·버튼

    private var flagButton: some View {
        Button {
            guard step.action == .flagMode || flagStep else { return }
            Haptics.tap()
            flagMode.toggle()
            if step.action == .flagMode, flagMode { next() }
        } label: {
            Image(systemName: "flag.fill")
                .font(.system(size: 22, weight: .bold))
                .foregroundColor(flagMode ? .white : Theme.textSecondary)
                .frame(width: 50, height: 50)
                .background(RoundedRectangle(cornerRadius: 10).fill(flagMode ? flagRed : Theme.fillElevated))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(flagMode ? "깃발 모드 켜짐" : "깃발 모드 꺼짐")
    }

    private var flagStep: Bool { if case .flag = step.action { return true }; return false }

    private var board: some View {
        VStack(spacing: 2) {
            ForEach(0..<script.rows, id: \.self) { r in
                HStack(spacing: 2) {
                    ForEach(0..<script.cols, id: \.self) { c in cell(PPos(r: r, c: c)) }
                }
            }
        }
        .padding(6)
        .background(RoundedRectangle(cornerRadius: 8).fill(Theme.boardFrame))
    }

    @ViewBuilder
    private func cell(_ p: PPos) -> some View {
        let d = grid[p.r][p.c]
        let vis = isVisible(p)
        CellView(cell: d, gameEnded: false, flagMode: flagMode, cellSize: cellSize,
                 onReveal: { reveal(p) }, onFlag: { flag(p) })
            .overlay { decoration(p, d) }
            .overlay {
                // 안개 — 구름 너머는 보이지도, 만져지지도 않는다.
                if !vis { RoundedRectangle(cornerRadius: 3).fill(fogColor).contentShape(Rectangle()) }
            }
            .overlay(ring(active: vis && isTarget(p), radius: 4))
            .overlay {
                if step.hint == p {
                    RoundedRectangle(cornerRadius: 4)
                        .stroke(gold.opacity(0.8), style: StrokeStyle(lineWidth: 2, dash: [4, 3]))
                        .allowsHitTesting(false)
                }
            }
    }

    /// 모드별 칸 표시 — 보물·파트너 칸·확성기·파트너 깃발·프런티어(실제 게임과 같은 색).
    @ViewBuilder
    private func decoration(_ p: PPos, _ d: Cell) -> some View {
        let unit = cellSize.width
        ZStack {
            if p == script.treasure {
                RoundedRectangle(cornerRadius: 3).fill(d.isRevealed ? Theme.cellRevealed : Theme.cellClosedTop)
                RoundedRectangle(cornerRadius: 3).fill(gold.opacity(d.isRevealed ? 0.32 : 0.18))
                Text("💎").font(.system(size: unit * 0.5)).opacity(d.isRevealed ? 1 : 0.5)
            } else if d.isRevealed && script.megaphones.contains(p) {
                RoundedRectangle(cornerRadius: 3).fill(Theme.cellRevealed)
                RoundedRectangle(cornerRadius: 3).fill(gold.opacity(0.30))
                Text("📣").font(.system(size: unit * 0.55))
            } else if partner.contains(p) {
                RoundedRectangle(cornerRadius: 3).fill(partnerColor.opacity(0.32))
            } else if !d.isRevealed && script.partnerFlags.contains(p) {
                Image(systemName: "flag.fill")
                    .font(.system(size: unit * 0.46))
                    .foregroundColor(partnerColor)
            }
            if script.frontierOnly && !isLast && isFrontier(p) {
                RoundedRectangle(cornerRadius: 3).stroke(gold.opacity(0.9), lineWidth: 1.6)
            }
        }
        .allowsHitTesting(false)
    }

    private func isTarget(_ p: PPos) -> Bool {
        switch step.action {
        case .tap(let t), .flag(let t), .chord(let t): return t == p
        default: return false
        }
    }

    /// 지금 해야 할 칸/버튼 — 흰 테두리 + 금빛 채움이 숨 쉬듯 반짝인다(금색 프런티어 테두리와 구분).
    private func ring(active: Bool, radius: CGFloat) -> some View {
        RoundedRectangle(cornerRadius: radius)
            .fill(gold.opacity(pulse ? 0.35 : 0.08))
            .overlay(RoundedRectangle(cornerRadius: radius).stroke(Color.white, lineWidth: 3))
            .shadow(color: gold, radius: pulse ? 10 : 3)
            .opacity(active ? 1 : 0)
            .allowsHitTesting(false)
    }

    // MARK: 규칙

    /// 내가 연 칸(파트너 칸 제외).
    private func isMine(_ p: PPos) -> Bool { grid[p.r][p.c].isRevealed && !partner.contains(p) }

    private func isVisible(_ p: PPos) -> Bool {
        guard let f = script.fogRadius else { return true }
        for dr in -f...f { for dc in -f...f {
            let q = PPos(r: p.r + dr, c: p.c + dc)
            if inBounds(q), isMine(q) { return true }
        } }
        return false
    }

    private func isFrontier(_ p: PPos) -> Bool {
        let d = grid[p.r][p.c]
        guard !d.isRevealed, !d.isFlagged, isVisible(p) else { return false }
        return neighbors(p).contains { isMine($0) }
    }

    // MARK: 동작 — 안내된 행동만 받는다

    private func next() {
        if isLast { onFinish() } else { stepIndex += 1 }
    }

    private func reveal(_ p: PPos) {
        guard !busy else { return }
        switch step.action {
        case .tap(let t) where t == p:
            Haptics.tap()
            if grid[p.r][p.c].isMine { stepOnMine(p) } else { flood(p); next() }
        case .chord(let t) where t == p:
            Haptics.tap()
            for n in neighbors(p) where !grid[n.r][n.c].isFlagged { flood(n) }
            next()
        default: break
        }
    }

    private func flag(_ p: PPos) {
        guard !busy, case .flag(let t) = step.action, t == p else { return }
        grid[p.r][p.c].isFlagged = true
        next()
    }

    /// 일부러 밟아보기 — 터진 뒤, 보물찾기면 주변이 도로 닫힌다.
    private func stepOnMine(_ p: PPos) {
        Haptics.notify(.error)
        grid[p.r][p.c].isRevealed = true
        grid[p.r][p.c].exploded = true
        guard let radius = script.mineResetRadius else { next(); return }
        busy = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.9) {
            withAnimation(.easeInOut(duration: 0.3)) { resetAround(p, radius: radius) }
            busy = false
            next()
        }
    }

    /// 주변을 닫고 밟은 지뢰는 치운다(실제 게임의 재배치 대신 고정 결과) → 출발점과 끊긴 열린 칸도 닫는다.
    private func resetAround(_ p: PPos, radius: Int) {
        var mines = script.mines
        mines.remove(p)
        var fresh = Self.makeGrid(script, mines: mines)
        let start = script.startOpen ?? p
        // 출발점에서 이어진 열린 칸만 유지
        var keep: Set<PPos> = []
        var stack = [start]
        while let q = stack.popLast() {
            guard !keep.contains(q), grid[q.r][q.c].isRevealed, !grid[q.r][q.c].isMine,
                  max(abs(q.r - p.r), abs(q.c - p.c)) > radius || q == script.treasure else { continue }
            keep.insert(q)
            stack += neighbors(q)
        }
        for q in keep { fresh[q.r][q.c].isRevealed = true }
        grid = fresh
    }

    private func flood(_ p: PPos) {
        var stack = [p]
        while let q = stack.popLast() {
            let d = grid[q.r][q.c]
            if d.isRevealed || d.isFlagged || d.isMine { continue }
            grid[q.r][q.c].isRevealed = true
            if d.adjacent == 0 && q != script.treasure { stack += neighbors(q) }
        }
    }

    private func floodPartner(_ p: PPos) {
        var stack = [p]
        while let q = stack.popLast() {
            let d = grid[q.r][q.c]
            if d.isRevealed || d.isMine { continue }
            grid[q.r][q.c].isRevealed = true
            partner.insert(q)
            if d.adjacent == 0 { stack += neighbors(q) }
        }
    }

    private func inBounds(_ p: PPos) -> Bool {
        (0..<script.rows).contains(p.r) && (0..<script.cols).contains(p.c)
    }

    private func neighbors(_ p: PPos) -> [PPos] {
        var out: [PPos] = []
        for dr in -1...1 { for dc in -1...1 where dr != 0 || dc != 0 {
            let q = PPos(r: p.r + dr, c: p.c + dc)
            if inBounds(q) { out.append(q) }
        } }
        return out
    }

    private static func makeGrid(_ s: PracticeScript, mines: Set<PPos>) -> [[Cell]] {
        (0..<s.rows).map { r in
            (0..<s.cols).map { c in
                var cell = Cell(id: r * s.cols + c)
                cell.isMine = mines.contains(PPos(r: r, c: c))
                for dr in -1...1 { for dc in -1...1 where (dr != 0 || dc != 0) && mines.contains(PPos(r: r + dr, c: c + dc)) {
                    cell.adjacent += 1
                } }
                return cell
            }
        }
    }
}

#Preview {
    PracticeView(script: OnboardKind.treasure.script, finishTitle: "닫기", onFinish: {})
}
