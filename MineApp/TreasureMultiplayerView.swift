import SwiftUI
import UIKit

/// 보물찾기에서 고를 수 있는 시작 방식.
enum TreasureLaunch: Identifiable {
    case solo
    case online(TreasureRaceEntry)
    var id: String {
        switch self {
        case .solo: return "solo"
        case .online(let e):
            switch e {
            case .quick: return "quick"
            case .host: return "host"
            case .join(let c): return "join-\(c)"
            }
        }
    }
}

/// 보물찾기 진입 허브 — 메뉴(혼자/온라인)에서 고르면 해당 화면으로, 게임에서 뒤로가면 메뉴로 복귀.
struct TreasureContainerView: View {
    let onClose: () -> Void
    @State private var launch: TreasureLaunch? = nil

    var body: some View {
        ZStack {
            if let launch {
                switch launch {
                case .solo:
                    TreasureView(onClose: { self.launch = nil })
                case .online(let entry):
                    TreasureMultiplayerView(entry: entry, onClose: { self.launch = nil })
                }
            } else {
                TreasureMenuView(onPick: { self.launch = $0 }, onClose: onClose)
            }
        }
    }
}

// MARK: - 메뉴 (혼자 / 온라인 랜덤 / 친구 방·코드)

private struct TreasureMenuView: View {
    let onPick: (TreasureLaunch) -> Void
    let onClose: () -> Void

    @State private var code = ""
    private var normalized: String { RoomCode.normalize(code) }
    private let gold = Color(red: 0.95, green: 0.78, blue: 0.30)
    private let accent = Color(red: 0.20, green: 0.62, blue: 0.50)
    private let friend = Color(red: 0.55, green: 0.35, blue: 0.85)

    var body: some View {
        ZStack(alignment: .topLeading) {
            Theme.bg.ignoresSafeArea()
            ScrollView(showsIndicators: false) {
                VStack(spacing: 14) {
                    header
                    bigButton(icon: "person.fill", title: "혼자 플레이",
                              subtitle: "가운데 보물까지 길 뚫기", color: gold) { onPick(.solo) }
                    divider
                    bigButton(icon: "bolt.fill", title: "온라인 랜덤 매칭",
                              subtitle: "같은 보드에서 먼저 보물 찾기", color: accent) { onPick(.online(.quick)) }
                    bigButton(icon: "person.badge.plus", title: "친구와 방 만들기",
                              subtitle: "코드를 발급해 초대", color: friend) { onPick(.online(.host)) }
                    joinRow
                    Spacer(minLength: 0)
                }
                .frame(maxWidth: 460)
                .padding(.horizontal, 20)
                .padding(.top, 64)
                .padding(.bottom, 28)
                .frame(maxWidth: .infinity)
            }
            Button(action: onClose) {
                Image(systemName: "xmark")
                    .font(.system(size: 15, weight: .bold))
                    .foregroundColor(Theme.textSecondary)
                    .frame(width: 36, height: 36)
                    .background(Circle().fill(Theme.fill))
            }
            .buttonStyle(.plain)
            .padding(16)
        }
    }

    private var header: some View {
        VStack(spacing: 6) {
            Text("💎").font(.system(size: 44))
            Text("보물찾기")
                .font(.system(size: 24, weight: .heavy, design: .rounded))
                .foregroundColor(Theme.text)
            Text("혼자 또는 온라인으로 보물까지 레이스")
                .font(.system(size: 13, weight: .medium))
                .foregroundColor(Theme.textSecondary)
        }
        .padding(.bottom, 4)
    }

    private func bigButton(icon: String, title: String, subtitle: String,
                           color: Color, action: @escaping () -> Void) -> some View {
        Button {
            Haptics.tap()
            action()
        } label: {
            HStack(spacing: 14) {
                Image(systemName: icon)
                    .font(.system(size: 20, weight: .semibold))
                    .foregroundColor(.white)
                    .frame(width: 30)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.system(size: 16, weight: .bold))
                        .foregroundColor(.white)
                    Text(subtitle)
                        .font(.system(size: 11, weight: .medium))
                        .foregroundColor(.white.opacity(0.9))
                }
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundColor(.white.opacity(0.9))
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 16)
            .background(RoundedRectangle(cornerRadius: 16).fill(color))
        }
        .buttonStyle(.plain)
    }

    private var joinRow: some View {
        HStack(spacing: 8) {
            TextField("", text: Binding(get: { code }, set: { code = RoomCode.normalize($0) }),
                      prompt: Text("코드로 참가 (예: ABC234)").foregroundColor(Theme.textTertiary))
                .font(.system(size: 16, weight: .bold, design: .monospaced))
                .foregroundColor(Theme.text)
                .tracking(3)
                .autocorrectionDisabled()
                .textInputAutocapitalization(.characters)
                .padding(.horizontal, 14)
                .frame(height: 48)
                .background(RoundedRectangle(cornerRadius: 12).fill(Theme.fill))
            Button {
                Haptics.tap()
                onPick(.online(.join(code: normalized)))
            } label: {
                Text("참가")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundColor(.white)
                    .frame(width: 72, height: 48)
                    .background(RoundedRectangle(cornerRadius: 12)
                        .fill(normalized.count >= 4 ? friend : Theme.fillElevated))
            }
            .buttonStyle(.plain)
            .disabled(normalized.count < 4)
        }
    }

    private var divider: some View {
        Rectangle().fill(Theme.fillElevated).frame(height: 1).padding(.vertical, 2)
    }
}

// MARK: - 멀티 레이스 화면

/// 보물찾기 온라인 레이스: 상대 검색 → 같은 보드 레이스 → 결과.
struct TreasureMultiplayerView: View {
    @StateObject private var vm: TreasureRaceViewModel
    @State private var flagMode = true
    @State private var probing = false     // 자동깃발 아이템 발동 대기
    let entry: TreasureRaceEntry
    let onClose: () -> Void

    private let meColor = Color(red: 0.20, green: 0.55, blue: 0.95)
    private let oppColor = Color(red: 0.95, green: 0.45, blue: 0.30)
    private let gold = Color(red: 0.95, green: 0.78, blue: 0.30)

    init(entry: TreasureRaceEntry, onClose: @escaping () -> Void) {
        self.entry = entry
        self.onClose = onClose
        _vm = StateObject(wrappedValue: TreasureRaceViewModel(service: Self.makeService()))
    }

    private static func makeService() -> MatchService {
        #if canImport(FirebaseFirestore)
        return FirebaseMatchService(kind: "treasure")
        #else
        return MockMatchService()
        #endif
    }

    var body: some View {
        ZStack {
            Theme.bg.ignoresSafeArea()
            switch vm.flow {
            case .searching: searchingView
            case .racing, .finished: raceView
            }
            // 자동깃발 아이템 — 큰 보드라 오른쪽 엣지 서랍으로.
            if vm.flow == .racing {
                AutoFlagDock(tickets: vm.game.autoFlagTickets,
                             isPlaying: vm.game.state == .playing && !vm.game.stunned,
                             usesEdgeDrawer: true,
                             probing: $probing,
                             drawerBottomPadding: 40)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
            }
            if vm.flow == .finished, let result = vm.result {
                resultOverlay(result).transition(.opacity)
            }
            if vm.flow == .racing, vm.game.stunned {
                stunBanner.transition(.move(edge: .top).combined(with: .opacity))
            }
        }
        .animation(.easeInOut(duration: 0.15), value: vm.game.stunned)
        .onAppear { vm.start(entry) }
        .onDisappear { vm.leave() }
        // 레이스가 아니거나 지뢰로 멈춘 동안엔 발동 대기를 해제한다.
        .onChange(of: vm.flow) { _, flow in if flow != .racing { probing = false } }
        .onChange(of: vm.game.stunned) { _, stunned in if stunned { probing = false } }
    }

    /// 자동깃발 발동 중 숫자 칸을 탭하면 호출 — 주변 지뢰에 깃발을 꽂고 발동을 끈다.
    private func handleProbe(_ r: Int, _ c: Int) {
        vm.game.useAutoFlag(r, c)
        probing = false
    }

    /// 지뢰를 밟아 잠깐 멈춘 동안 표시되는 배너.
    private var stunBanner: some View {
        VStack {
            HStack(spacing: 8) {
                Text("💥").font(.system(size: 18))
                Text("지뢰! 잠깐 멈춤…")
                    .font(.system(size: 14, weight: .bold))
                    .foregroundColor(.white)
            }
            .padding(.horizontal, 16).padding(.vertical, 10)
            .background(RoundedRectangle(cornerRadius: 14).fill(Color.red.opacity(0.85)))
            .padding(.top, 10)
            Spacer()
        }
    }

    // MARK: 검색 중

    @ViewBuilder
    private var searchingView: some View {
        if let failure = vm.failure {
            matchFailedView(failure)
        } else {
            VStack(spacing: 20) {
                Spacer()
                ProgressView().scaleEffect(1.6).tint(Theme.textSecondary)
                Text(searchingTitle)
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundColor(Theme.text)
                if case .host = entry {
                    roomCodeBlock
                } else {
                    Text("같은 보드에서 먼저 가운데 💎를 여는 사람이 승")
                        .font(.system(size: 13))
                        .foregroundColor(Theme.textSecondary)
                        .multilineTextAlignment(.center)
                }
                Spacer()
                Button("취소", action: onClose)
                    .font(.system(size: 16, weight: .medium))
                    .foregroundColor(Theme.textSecondary)
                    .padding(.bottom, 24)
            }
        }
    }

    private var searchingTitle: String {
        switch entry {
        case .host:  return "상대 입장을 기다리는 중…"
        case .join:  return "방에 입장 중…"
        case .quick: return "상대를 찾는 중…"
        }
    }

    @ViewBuilder
    private var roomCodeBlock: some View {
        if let code = vm.roomCode {
            VStack(spacing: 10) {
                Text("방 코드")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(Theme.textSecondary)
                Text(code)
                    .font(.system(size: 34, weight: .heavy, design: .monospaced))
                    .tracking(6)
                    .foregroundColor(Theme.text)
                    .padding(.horizontal, 22).padding(.vertical, 12)
                    .background(RoundedRectangle(cornerRadius: 14).fill(Theme.fill))
                HStack(spacing: 10) {
                    Button {
                        UIPasteboard.general.string = code
                        Haptics.tap()
                    } label: {
                        Label("복사", systemImage: "doc.on.doc")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundColor(Theme.text)
                    }
                    ShareLink(item: "보물찾기 대결에 들어와요! 방 코드: \(code)") {
                        Label("공유", systemImage: "square.and.arrow.up")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundColor(Theme.text)
                    }
                }
                Text("친구가 이 코드를 입력하면 대결이 시작돼요")
                    .font(.system(size: 12))
                    .foregroundColor(Theme.textSecondary)
            }
        } else {
            Text("방을 만드는 중…")
                .font(.system(size: 13))
                .foregroundColor(Theme.textSecondary)
        }
    }

    private func matchFailedView(_ error: MatchError) -> some View {
        VStack(spacing: 16) {
            Spacer()
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 40))
                .foregroundColor(oppColor)
            Text(error.errorDescription ?? "매칭에 실패했어요")
                .font(.system(size: 17, weight: .semibold))
                .foregroundColor(Theme.text)
                .multilineTextAlignment(.center)
            Spacer()
            Button("돌아가기", action: onClose)
                .font(.system(size: 16, weight: .semibold))
                .foregroundColor(.white)
                .frame(maxWidth: .infinity).frame(height: 50)
                .background(RoundedRectangle(cornerRadius: 12).fill(meColor))
                .padding(.horizontal, 36)
                .padding(.bottom, 24)
        }
    }

    // MARK: 레이스

    private var raceView: some View {
        VStack(spacing: 10) {
            raceTopBar
            // 게스트(우하단 출발)는 보드를 뒤집어 그려 '내 출발점=좌상단'으로 통일한다.
            TreasureBoardView(game: vm.game, flagMode: flagMode, flipped: vm.game.myStart != (0, 0),
                              probeMode: probing, onProbe: handleProbe)
        }
        .padding(.horizontal, 12)
        .padding(.top, 8)
        .padding(.bottom, 12)
    }

    private var raceTopBar: some View {
        VStack(spacing: 8) {
            HStack {
                iconButton("xmark", action: onClose)
                Spacer()
                Text(timeLabel(vm.game.elapsed))
                    .font(.system(size: 18, weight: .bold, design: .monospaced))
                    .foregroundColor(Theme.textSecondary)
                Spacer()
                flagToggle
            }
            progressRow(label: "나", value: vm.game.progress, color: meColor)
            progressRow(label: vm.opponentName, value: vm.game.opponentProgress, color: oppColor)
        }
    }

    private func progressRow(label: String, value: Double, color: Color) -> some View {
        let clamped = max(0, min(1, value))
        return HStack(spacing: 8) {
            Text(label)
                .font(.system(size: 12, weight: .semibold))
                .foregroundColor(Theme.textSecondary)
                .lineLimit(1)
                .frame(width: 64, alignment: .leading)
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(Theme.fill)
                    Capsule().fill(color).frame(width: clamped * geo.size.width)
                }
            }
            .frame(height: 10)
            Text("\(Int((clamped * 100).rounded()))%")
                .font(.system(size: 13, weight: .bold, design: .rounded))
                .foregroundColor(color)
                .frame(width: 40, alignment: .trailing)
                .monospacedDigit()
        }
    }

    private func iconButton(_ symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 16, weight: .bold))
                .foregroundColor(Theme.textSecondary)
                .frame(width: 38, height: 38)
                .background(Circle().fill(Theme.fill))
        }
        .buttonStyle(.plain)
    }

    private var flagToggle: some View {
        Button {
            Haptics.tap()
            flagMode.toggle()
        } label: {
            Image(systemName: "flag.fill")
                .font(.system(size: 18, weight: .bold))
                .foregroundColor(flagMode ? .white : Theme.textSecondary)
                .frame(width: 38, height: 38)
                .background(Circle().fill(flagMode
                    ? Color(red: 0.90, green: 0.30, blue: 0.24)
                    : Theme.fill))
        }
        .buttonStyle(.plain)
    }

    // MARK: 결과

    private func resultOverlay(_ result: RaceResult) -> some View {
        ZStack {
            Color.black.opacity(0.6).ignoresSafeArea()
            VStack(spacing: 12) {
                Text(result == .win ? "🏆" : "💎").font(.system(size: 54))
                Text(result == .win ? "승리!" : "패배")
                    .font(.system(size: 24, weight: .bold))
                    .foregroundColor(Theme.text)
                Text(resultSubtitle(result))
                    .font(.system(size: 14))
                    .foregroundColor(Theme.textSecondary)
                    .multilineTextAlignment(.center)

                Button {
                    vm.rematch()
                } label: {
                    Text("다시 매칭")
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundColor(.white)
                        .frame(maxWidth: .infinity).frame(height: 50)
                        .background(RoundedRectangle(cornerRadius: 12).fill(meColor))
                }
                .buttonStyle(.plain)
                .padding(.top, 6)

                Button("나가기", action: onClose)
                    .font(.system(size: 14, weight: .medium))
                    .foregroundColor(Theme.textSecondary)
            }
            .padding(26)
            .frame(maxWidth: 300)
            .background(
                RoundedRectangle(cornerRadius: 20).fill(Theme.fill)
                    .overlay(RoundedRectangle(cornerRadius: 20).stroke(Theme.fillElevated, lineWidth: 1))
            )
            .padding(36)
        }
    }

    private func resultSubtitle(_ result: RaceResult) -> String {
        if vm.opponentLeft { return "상대가 나가서 승리했어요" }
        return result == .win ? "보물을 먼저 찾았어요!" : "상대가 먼저 보물을 찾았어요"
    }

    private func timeLabel(_ sec: Int) -> String {
        sec < 60 ? "\(sec)초" : String(format: "%d:%02d", sec / 60, sec % 60)
    }
}
