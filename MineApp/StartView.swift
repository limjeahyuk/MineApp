import SwiftUI

/// 홈에서 시작할 수 있는 게임 종류 (난이도 포함)
enum GameLaunch: Identifiable {
    case solo(Difficulty)
    case versus(Difficulty)
    case multiplayer(Difficulty)

    var id: String {
        switch self {
        case .solo(let d):        return "solo-\(d.rawValue)"
        case .versus(let d):      return "versus-\(d.rawValue)"
        case .multiplayer(let d): return "multi-\(d.rawValue)"
        }
    }

    var difficulty: Difficulty {
        switch self {
        case .solo(let d), .versus(let d), .multiplayer(let d): return d
        }
    }
}

/// 앱 루트 — 시작 페이지와 각 게임 화면(혼자·대전·멀티)을 전환한다.
struct RootView: View {
    @State private var launch: GameLaunch? = nil

    var body: some View {
        ZStack {
            if let launch {
                gameView(for: launch)
                    .transition(.opacity)
            } else {
                StartView(onLaunch: start)
                    .transition(.opacity)
            }
        }
    }

    @ViewBuilder
    private func gameView(for launch: GameLaunch) -> some View {
        switch launch {
        case .solo(let d):
            ContentView(initialDifficulty: d, initialMode: .solo, onHome: goHome)
        case .versus(let d):
            ContentView(initialDifficulty: d, initialMode: .versus, onHome: goHome)
        case .multiplayer(let d):
            MultiplayerView(difficulty: d, onClose: goHome)
        }
    }

    /// 난이도에 맞춰 방향을 맞추고 게임 화면으로 전환
    private func start(_ launch: GameLaunch) {
        setAppOrientation(launch.difficulty.prefersLandscape ? .landscapeRight : .portrait)
        withAnimation(.easeInOut(duration: 0.25)) { self.launch = launch }
    }

    /// 시작 화면으로 — 세로로 되돌린다.
    private func goHome() {
        setAppOrientation(.portrait)
        withAnimation(.easeInOut(duration: 0.25)) { launch = nil }
    }
}

/// 시작 페이지 — 혼자(난이도 카드) + 함께하기(멀티/대전)에서 골라 시작한다.
struct StartView: View {
    let onLaunch: (GameLaunch) -> Void

    /// 난이도 선택 시트를 띄울 함께하기 모드 (nil이면 닫힘)
    @State private var pickerFor: MultiMode? = nil

    private let appBackground = Color(red: 0.07, green: 0.08, blue: 0.10)
    private let contentMaxWidth: CGFloat = 460

    /// 시작 전 난이도 선택이 필요한 "함께하기" 모드
    enum MultiMode: Identifiable {
        case multiplayer, versus
        var id: Int { self == .multiplayer ? 0 : 1 }
        var title: String { self == .multiplayer ? "멀티플레이 레이스" : "판 코드 대전" }
        var subtitle: String { self == .multiplayer ? "온라인 동시 레이스" : "같은 판 코드로 대결" }
        var icon: String { self == .multiplayer ? "person.2.fill" : "number" }
        var color: Color {
            self == .multiplayer
                ? Color(red: 0.20, green: 0.55, blue: 0.95)
                : Color(red: 0.46, green: 0.42, blue: 0.82)
        }
    }

    var body: some View {
        ScrollView(showsIndicators: false) {
            VStack(spacing: 18) {
                titleBlock
                soloSection
                multiSection
                footer
            }
            .frame(maxWidth: contentMaxWidth)
            .padding(.horizontal, 20)
            .padding(.top, 28)
            .padding(.bottom, 24)
            .frame(maxWidth: .infinity)
        }
        .background(appBackground.ignoresSafeArea())
        .sheet(item: $pickerFor) { mode in
            DifficultyPicker(title: mode.title) { d in
                pickerFor = nil
                switch mode {
                case .multiplayer: onLaunch(.multiplayer(d))
                case .versus:      onLaunch(.versus(d))
                }
            }
            .presentationDetents([.medium, .large])
            .presentationDragIndicator(.visible)
        }
    }

    // MARK: 타이틀

    private var titleBlock: some View {
        VStack(spacing: 8) {
            Text("💣").font(.system(size: 52))
            Text("지뢰 찾기")
                .font(.system(size: 30, weight: .heavy, design: .rounded))
                .foregroundColor(.white)
            Text("난이도를 선택해 시작하세요")
                .font(.system(size: 14, weight: .medium))
                .foregroundColor(Color(white: 0.55))
        }
    }

    // MARK: 혼자 (난이도 카드)

    private var soloSection: some View {
        VStack(spacing: 10) {
            ForEach(Difficulty.allCases) { soloCard($0) }
        }
    }

    private func soloCard(_ d: Difficulty) -> some View {
        Button {
            Haptics.tap()
            onLaunch(.solo(d))
        } label: {
            HStack(spacing: 14) {
                ZStack {
                    RoundedRectangle(cornerRadius: 12)
                        .fill(accent(d).opacity(0.18))
                        .frame(width: 48, height: 48)
                    Text(badge(d)).font(.system(size: 24))
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text(d.rawValue)
                        .font(.system(size: 18, weight: .bold))
                        .foregroundColor(.white)
                    Text("\(d.rows) × \(d.cols) · 지뢰 \(d.mineCount)")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundColor(Color(white: 0.55))
                }
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundColor(Color(white: 0.4))
            }
            .padding(.horizontal, 15)
            .padding(.vertical, 12)
            .background(
                RoundedRectangle(cornerRadius: 15)
                    .fill(Color(white: 0.13))
                    .overlay(RoundedRectangle(cornerRadius: 15)
                        .stroke(accent(d).opacity(0.35), lineWidth: 1))
            )
        }
        .buttonStyle(.plain)
    }

    // MARK: 함께하기 (멀티 / 대전)

    private var multiSection: some View {
        VStack(spacing: 10) {
            HStack(spacing: 8) {
                divider
                Text("함께하기")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(Color(white: 0.45))
                divider
            }
            HStack(spacing: 10) {
                multiButton(.multiplayer)
                multiButton(.versus)
            }
        }
    }

    private var divider: some View {
        Rectangle().fill(Color(white: 0.2)).frame(height: 1)
    }

    private func multiButton(_ mode: MultiMode) -> some View {
        Button {
            Haptics.tap()
            pickerFor = mode
        } label: {
            VStack(spacing: 7) {
                Image(systemName: mode.icon)
                    .font(.system(size: 22, weight: .semibold))
                    .foregroundColor(.white)
                Text(mode.title)
                    .font(.system(size: 14, weight: .bold))
                    .foregroundColor(.white)
                Text(mode.subtitle)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundColor(Color(white: 0.9))
            }
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity)
            .frame(height: 104)
            .background(RoundedRectangle(cornerRadius: 16).fill(mode.color))
        }
        .buttonStyle(.plain)
    }

    private var footer: some View {
        Text("탭으로 칸 열기 · 길게 눌러 깃발")
            .font(.system(size: 12))
            .foregroundColor(Color(white: 0.4))
            .padding(.top, 2)
    }

    // 난이도별 강조색 / 아이콘
    private func accent(_ d: Difficulty) -> Color {
        switch d {
        case .beginner:     return Color(red: 0.30, green: 0.78, blue: 0.45)
        case .intermediate: return Color(red: 0.25, green: 0.55, blue: 0.95)
        case .expert:       return Color(red: 0.95, green: 0.55, blue: 0.25)
        case .ultimate:     return Color(red: 0.80, green: 0.35, blue: 0.85)
        }
    }

    private func badge(_ d: Difficulty) -> String {
        switch d {
        case .beginner:     return "🌱"
        case .intermediate: return "⚡️"
        case .expert:       return "🔥"
        case .ultimate:     return "👑"
        }
    }
}

/// 멀티/대전 시작 전 난이도 선택 시트
private struct DifficultyPicker: View {
    let title: String
    let onPick: (Difficulty) -> Void

    private let sheetBackground = Color(red: 0.10, green: 0.11, blue: 0.13)

    var body: some View {
        VStack(spacing: 0) {
            VStack(spacing: 4) {
                Text(title)
                    .font(.system(size: 18, weight: .bold))
                    .foregroundColor(.white)
                Text("난이도를 선택하세요")
                    .font(.system(size: 13))
                    .foregroundColor(Color(white: 0.55))
            }
            .padding(.top, 22)
            .padding(.bottom, 16)

            VStack(spacing: 10) {
                ForEach(Difficulty.allCases) { d in
                    Button {
                        Haptics.tap()
                        onPick(d)
                    } label: {
                        HStack {
                            Text(d.rawValue)
                                .font(.system(size: 17, weight: .bold))
                                .foregroundColor(.white)
                            Spacer()
                            Text("\(d.rows)×\(d.cols) · 지뢰 \(d.mineCount)")
                                .font(.system(size: 13, weight: .medium))
                                .foregroundColor(Color(white: 0.55))
                            Image(systemName: "chevron.right")
                                .font(.system(size: 13, weight: .bold))
                                .foregroundColor(Color(white: 0.4))
                                .padding(.leading, 4)
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 15)
                        .background(RoundedRectangle(cornerRadius: 12).fill(Color(white: 0.16)))
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 20)

            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(sheetBackground.ignoresSafeArea())
        .preferredColorScheme(.dark)
    }
}

#Preview {
    RootView()
        .preferredColorScheme(.dark)
}
