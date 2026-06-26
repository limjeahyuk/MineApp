import SwiftUI
import Combine

// MARK: - "너에게 닿기를" 협동 로컬 시뮬레이터 (개발/검증용)

/// 한 기기에서 호스트와 게스트를 동시에 띄워, 실제 매칭(Firebase) 없이도
/// "두 사람이 정말 서로 다른 곳에서 시작하는지 → 서로에게 파 들어가 만나는지"를 눈으로 확인한다.
///
/// production `TouchModel` 두 개를 그대로 쓰고, 사이를 인메모리 루프백으로 잇는다
/// (Firebase의 reveal/flag 동기화와 동일한 모양: 한 쪽이 연 칸/깃발이 상대 보드에 상대 색으로 반영).
/// 역할 배정도 실제와 동일하게 호스트=asHost(true)=시작점 A, 게스트=asHost(false)=시작점 B로 둔다.
///
/// 실행: 스킴 인자에 `--touchsim` 을 추가하면 앱이 이 화면으로 바로 뜬다(MineAppApp 라우팅).
@MainActor
final class TouchCoopSim: ObservableObject {
    let host = TouchModel(size: 80)
    let guest = TouchModel(size: 80)

    @Published private(set) var seed: UInt64 = 0
    @Published private(set) var autoPlaying = false

    private var hostFlags = Set<Int>()
    private var guestFlags = Set<Int>()
    private var cancellables = Set<AnyCancellable>()
    private var autoTimer: Timer?

    init() {
        // 어느 모델이 바뀌든 헤더(시작점·만남 상태)가 즉시 갱신되도록 변경을 위로 전달.
        host.objectWillChange.sink { [weak self] in self?.objectWillChange.send() }.store(in: &cancellables)
        guest.objectWillChange.sink { [weak self] in self?.objectWillChange.send() }.store(in: &cancellables)
        roll()
    }

    deinit { autoTimer?.invalidate() }

    // MARK: 시작 / 재시작

    /// 새 랜덤 시드로 두 모델을 같은 보드 위에 시작한다(호스트=A, 게스트=B).
    func roll() { start(seed: UInt64(UInt32.random(in: 0...UInt32.max))) }
    /// 같은 시드로 처음부터 다시.
    func reset() { start(seed: seed) }

    private func start(seed: UInt64) {
        stopAuto()
        // 1) 루프백을 끊은 채 두 모델을 같은 시드로 시작(시작 자동 오픈이 상대에게 새지 않게).
        detachLoopback()
        hostFlags.removeAll(); guestFlags.removeAll()
        host.startShared(seed: seed, asHost: true)    // 호스트 = 시작점 A
        guest.startShared(seed: seed, asHost: false)  // 게스트 = 시작점 B
        // 2) 루프백을 연결하고, 시작 시 각자 연 영역을 한 번 교차 반영(상대 색으로 보이게).
        attachLoopback()
        host.applyRemote(SharedBoardState(revealed: revealedIndices(of: guest)))
        guest.applyRemote(SharedBoardState(revealed: revealedIndices(of: host)))
        self.seed = seed
    }

    // MARK: 진단값

    var hostStart: (Int, Int) { host.myStart }
    var guestStart: (Int, Int) { guest.myStart }
    /// 두 시작점의 체비셰프 거리(원래 minSeparation 이상이어야 한다).
    var separation: Int { max(abs(hostStart.0 - guestStart.0), abs(hostStart.1 - guestStart.1)) }
    /// 같은 칸에서 시작하면 버그(서로 다른 곳에서 태어나야 정상).
    var bornSamePlace: Bool { hostStart == guestStart }
    /// 호스트가 보는 "상대 시작점"이 게스트의 실제 시작점과 일치해야 정상(교차 일치).
    var crossConsistent: Bool { host.oppStart == guest.myStart && guest.oppStart == host.myStart }
    /// 두 모델이 같은 보드를 보고 있는지(요약값으로 빠르게 비교).
    var sameBoard: Bool { host.seed == guest.seed }
    var met: Bool { host.won && guest.won }

    // MARK: 자동 플레이 — 서로에게 파 들어가 만나는 과정을 시연

    func toggleAuto() { autoPlaying ? stopAuto() : startAuto() }

    private func startAuto() {
        guard !met else { return }
        autoPlaying = true
        autoTimer?.invalidate()
        autoTimer = Timer.scheduledTimer(withTimeInterval: 0.12, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.autoStep() }
        }
    }

    func stopAuto() { autoPlaying = false; autoTimer?.invalidate(); autoTimer = nil }

    private func autoStep() {
        autoMove(host)
        autoMove(guest)
        if met { stopAuto() }
    }

    /// 프런티어 중 '상대 시작점'에 가장 가까운 안전 칸을 연다(시연이라 지뢰는 미리 피한다).
    private func autoMove(_ m: TouchModel) {
        guard m.state == .playing, !m.stunned else { return }
        let t = m.oppStart
        var best: (Int, Int)?
        var bestD = Int.max
        for r in 0..<m.size {
            for c in 0..<m.size {
                let cell = m.grid[r][c]
                guard !cell.isRevealed, !cell.isMine, !cell.isFlagged, m.isFrontier(r, c) else { continue }
                let d = max(abs(r - t.0), abs(c - t.1))
                if d < bestD { bestD = d; best = (r, c) }
            }
        }
        if let b = best { m.tap(b.0, b.1) }
    }

    // MARK: 루프백(인메모리) — Firebase reveal/flag 동기화와 같은 모양

    private func attachLoopback() {
        host.onPushReveal = { [weak self] safe, exploded in
            guard let self else { return }
            self.guest.applyRemote(SharedBoardState(revealed: safe, exploded: exploded,
                                                    oppFlags: Array(self.hostFlags)))
        }
        guest.onPushReveal = { [weak self] safe, exploded in
            guard let self else { return }
            self.host.applyRemote(SharedBoardState(revealed: safe, exploded: exploded,
                                                   oppFlags: Array(self.guestFlags)))
        }
        host.onPushFlag = { [weak self] idx, set in
            guard let self else { return }
            if set { self.hostFlags.insert(idx) } else { self.hostFlags.remove(idx) }
            self.guest.applyRemote(SharedBoardState(oppFlags: Array(self.hostFlags)))
        }
        guest.onPushFlag = { [weak self] idx, set in
            guard let self else { return }
            if set { self.guestFlags.insert(idx) } else { self.guestFlags.remove(idx) }
            self.host.applyRemote(SharedBoardState(oppFlags: Array(self.guestFlags)))
        }
        host.onMineHitPenalty = { [weak self] in self?.guest.dropRandomFlag() }
        guest.onMineHitPenalty = { [weak self] in self?.host.dropRandomFlag() }
    }

    private func detachLoopback() {
        for m in [host, guest] {
            m.onPushReveal = nil; m.onPushFlag = nil
            m.onMineHitPenalty = nil; m.onMegaphone = nil
        }
    }

    private func revealedIndices(of m: TouchModel) -> [Int] {
        var out: [Int] = []
        for r in 0..<m.size {
            for c in 0..<m.size where m.grid[r][c].isRevealed && m.grid[r][c].owner == .me {
                out.append(r * m.size + c)
            }
        }
        return out
    }
}

/// 협동 시뮬 화면 — 진단 카드 + 호스트/게스트 시점 전환 + 자동 만남 시연.
struct TouchCoopSimView: View {
    @StateObject private var sim = TouchCoopSim()
    @State private var viewing: Side = .host
    /// 루트로 띄울 땐(`--touchsim`) 닫을 곳이 없어 nil. 시트로 띄우면 닫기 버튼을 단다.
    var onClose: (() -> Void)? = nil

    enum Side: String, CaseIterable, Identifiable {
        case host = "호스트", guest = "게스트"
        var id: String { rawValue }
    }

    private let meColor = Color(red: 0.20, green: 0.55, blue: 0.95)
    private let oppColor = Color(red: 0.95, green: 0.45, blue: 0.30)
    private let okColor = Color(red: 0.30, green: 0.72, blue: 0.45)
    private let badColor = Color(red: 0.90, green: 0.30, blue: 0.24)

    private var current: TouchModel { viewing == .host ? sim.host : sim.guest }

    var body: some View {
        VStack(spacing: 10) {
            header
            verdictCard
            controls
            Picker("시점", selection: $viewing) {
                ForEach(Side.allCases) { Text("\($0.rawValue) 시점").tag($0) }
            }
            .pickerStyle(.segmented)
            TouchBoardView(game: current, flagMode: false)
                .id(viewing)   // 시점 전환 시 보드를 새로 만들어 그 사람 시작점으로 재중앙 정렬
        }
        .padding(12)
        .background(Theme.bg.ignoresSafeArea())
    }

    private var header: some View {
        HStack {
            if let onClose {
                Button(action: onClose) {
                    Image(systemName: "xmark")
                        .font(.system(size: 15, weight: .bold))
                        .foregroundColor(Theme.textSecondary)
                        .frame(width: 34, height: 34)
                        .background(Circle().fill(Theme.fill))
                }
                .buttonStyle(.plain)
            }
            Spacer()
            Text("협동 시뮬 · seed \(sim.seed)")
                .font(.system(size: 12, weight: .semibold, design: .monospaced))
                .foregroundColor(Theme.textSecondary)
                .lineLimit(1).minimumScaleFactor(0.7)
            Spacer()
            if onClose != nil { Color.clear.frame(width: 34, height: 34) }  // 가운데 정렬 보정
        }
    }

    private var verdictCard: some View {
        VStack(spacing: 8) {
            HStack(spacing: 12) {
                startChip(label: "호스트 시작", point: sim.hostStart, color: meColor)
                startChip(label: "게스트 시작", point: sim.guestStart, color: oppColor)
            }
            // 핵심 판정: 서로 다른 곳에서 태어났는가?
            Text(sim.bornSamePlace
                 ? "❌ 같은 칸에서 시작 — 버그!"
                 : "✅ 서로 다른 곳에서 시작 · \(sim.separation)칸 떨어짐")
                .font(.system(size: 15, weight: .heavy))
                .foregroundColor(sim.bornSamePlace ? badColor : okColor)

            HStack(spacing: 14) {
                flag("같은 보드", ok: sim.sameBoard)
                flag("교차 일치", ok: sim.crossConsistent)
            }
            .font(.system(size: 11, weight: .semibold))

            if sim.met {
                Text("🤝 두 사람이 만났어요! (\(timeLabel(max(sim.host.elapsed, sim.guest.elapsed))))")
                    .font(.system(size: 14, weight: .bold))
                    .foregroundColor(okColor)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(14)
        .background(RoundedRectangle(cornerRadius: 14).fill(Theme.fill))
    }

    private func startChip(label: String, point: (Int, Int), color: Color) -> some View {
        VStack(spacing: 2) {
            Text(label)
                .font(.system(size: 11, weight: .semibold))
                .foregroundColor(Theme.textSecondary)
            Text("(\(point.0), \(point.1))")
                .font(.system(size: 17, weight: .heavy, design: .monospaced))
                .foregroundColor(color)
        }
        .frame(maxWidth: .infinity)
    }

    private func flag(_ label: String, ok: Bool) -> some View {
        HStack(spacing: 4) {
            Image(systemName: ok ? "checkmark.circle.fill" : "xmark.circle.fill")
                .foregroundColor(ok ? okColor : badColor)
            Text(label).foregroundColor(Theme.textSecondary)
        }
    }

    private var controls: some View {
        HStack(spacing: 8) {
            simButton("새 시드", system: "dice.fill", tint: meColor) {
                sim.roll(); viewing = .host
            }
            simButton(sim.autoPlaying ? "멈춤" : "자동으로 만나기",
                      system: sim.autoPlaying ? "stop.fill" : "play.fill",
                      tint: okColor, disabled: sim.met) {
                sim.toggleAuto()
            }
            simButton("리셋", system: "arrow.counterclockwise", tint: Theme.textSecondary) {
                sim.reset(); viewing = .host
            }
        }
    }

    private func simButton(_ title: String, system: String, tint: Color,
                           disabled: Bool = false, action: @escaping () -> Void) -> some View {
        Button {
            Haptics.tap()
            action()
        } label: {
            Label(title, systemImage: system)
                .font(.system(size: 13, weight: .bold))
                .foregroundColor(.white)
                .frame(maxWidth: .infinity)
                .frame(height: 42)
                .background(RoundedRectangle(cornerRadius: 11).fill(tint.opacity(disabled ? 0.4 : 1)))
        }
        .buttonStyle(.plain)
        .disabled(disabled)
    }

    private func timeLabel(_ sec: Int) -> String {
        sec < 60 ? "\(sec)초" : String(format: "%d:%02d", sec / 60, sec % 60)
    }
}
