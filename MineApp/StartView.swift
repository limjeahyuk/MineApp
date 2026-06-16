import SwiftUI

/// 홈에서 시작할 수 있는 게임 종류 (난이도 포함)
enum GameLaunch: Identifiable {
    case solo(Difficulty)
    case quickRace(Difficulty)               // 자동 대기열 매칭
    case bot(Difficulty, RaceRule)           // 봇과 대전 (규칙 선택)
    case hostRoom(Difficulty, RaceRule)      // 방 만들기(코드 발급, 규칙 선택)
    case joinRoom(code: String)              // 코드로 참가

    var id: String {
        switch self {
        case .solo(let d):         return "solo-\(d.rawValue)"
        case .quickRace(let d):    return "quick-\(d.rawValue)"
        case .bot(let d, let r):   return "bot-\(d.rawValue)-\(r.rawValue)"
        case .hostRoom(let d, let r): return "host-\(d.rawValue)-\(r.rawValue)"
        case .joinRoom(let c):     return "join-\(c)"
        }
    }

    /// 시작 시 가로 화면이 필요한지(참가는 매칭 전이라 세로로 시작 후 보정).
    var prefersLandscape: Bool {
        switch self {
        case .solo(let d), .quickRace(let d), .bot(let d, _), .hostRoom(let d, _):
            return d.prefersLandscape
        case .joinRoom:
            return false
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
            ContentView(initialDifficulty: d, onHome: goHome)
        case .quickRace(let d):
            MultiplayerView(mode: .quick(d), onClose: goHome)
        case .bot(let d, let rule):
            MultiplayerView(mode: .bot(d, rule), onClose: goHome)
        case .hostRoom(let d, let rule):
            MultiplayerView(mode: .host(d, rule), onClose: goHome)
        case .joinRoom(let code):
            MultiplayerView(mode: .join(code: code), onClose: goHome)
        }
    }

    /// 난이도에 맞춰 방향을 맞추고 게임 화면으로 전환
    private func start(_ launch: GameLaunch) {
        setAppOrientation(launch.prefersLandscape ? .landscapeRight : .portrait)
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
    /// 친구와 대전(방 코드) 시트 표시 여부
    @State private var showFriend = false
    /// 랭킹 화면 표시 여부
    @State private var showRanking = false

    private let appBackground = Color(red: 0.07, green: 0.08, blue: 0.10)
    private let contentMaxWidth: CGFloat = 460

    /// 시작 전 난이도 선택이 필요한 "함께하기" 모드
    enum MultiMode: Int, Identifiable, CaseIterable {
        case multiplayer, bot
        var id: Int { rawValue }
        var title: String {
            switch self {
            case .multiplayer: return "멀티플레이 레이스"
            case .bot:         return "봇과 대전"
            }
        }
        var subtitle: String {
            switch self {
            case .multiplayer: return "온라인 동시 레이스"
            case .bot:         return "스피드·지뢰 대결"
            }
        }
        var icon: String {
            switch self {
            case .multiplayer: return "person.2.fill"
            case .bot:         return "cpu"
            }
        }
        var color: Color {
            switch self {
            case .multiplayer: return Color(red: 0.20, green: 0.55, blue: 0.95)
            case .bot:         return Color(red: 0.20, green: 0.62, blue: 0.50)
            }
        }
    }

    var body: some View {
        ScrollView(showsIndicators: false) {
            VStack(spacing: 18) {
                titleBlock
                soloSection
                multiSection
                rankingButton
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
            DifficultyPicker(title: mode.title, showRule: mode == .bot) { d, rule in
                pickerFor = nil
                switch mode {
                case .multiplayer: onLaunch(.quickRace(d))
                case .bot:         onLaunch(.bot(d, rule))
                }
            }
            .presentationDetents([.medium, .large])
            .presentationDragIndicator(.visible)
        }
        .sheet(isPresented: $showFriend) {
            FriendRoomSheet(
                onHost: { d, rule in showFriend = false; onLaunch(.hostRoom(d, rule)) },
                onJoin: { code in showFriend = false; onLaunch(.joinRoom(code: code)) }
            )
            .presentationDetents([.large])
            .presentationDragIndicator(.visible)
        }
        .sheet(isPresented: $showRanking) {
            RankingView(onClose: { showRanking = false })
        }
    }

    // MARK: 랭킹 진입

    /// 난이도별 최고 기록 + 전체 랭킹 보기
    private var rankingButton: some View {
        Button {
            Haptics.tap()
            showRanking = true
        } label: {
            HStack(spacing: 12) {
                Image(systemName: "trophy.fill")
                    .font(.system(size: 20, weight: .semibold))
                    .foregroundColor(.black)
                VStack(alignment: .leading, spacing: 2) {
                    Text("랭킹")
                        .font(.system(size: 15, weight: .bold))
                        .foregroundColor(.black)
                    Text("난이도별 최고 기록 · 전체 순위")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundColor(.black.opacity(0.65))
                }
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundColor(.black.opacity(0.55))
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 14)
            .background(RoundedRectangle(cornerRadius: 16).fill(Color(red: 0.95, green: 0.78, blue: 0.30)))
        }
        .buttonStyle(.plain)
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

    // MARK: 함께하기 (멀티 / 봇)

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
                multiButton(.bot)
            }
            friendButton
        }
    }

    /// 방 코드로 친구를 초대해 실시간 대결
    private var friendButton: some View {
        Button {
            Haptics.tap()
            showFriend = true
        } label: {
            HStack(spacing: 12) {
                Image(systemName: "person.badge.plus")
                    .font(.system(size: 20, weight: .semibold))
                    .foregroundColor(.white)
                VStack(alignment: .leading, spacing: 2) {
                    Text("친구와 대전")
                        .font(.system(size: 15, weight: .bold))
                        .foregroundColor(.white)
                    Text("방 코드로 초대 · 실시간 대결")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundColor(Color(white: 0.9))
                }
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundColor(Color(white: 0.85))
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 14)
            .background(RoundedRectangle(cornerRadius: 16).fill(Color(red: 0.55, green: 0.35, blue: 0.85)))
        }
        .buttonStyle(.plain)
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

/// 멀티/대전 시작 전 난이도 선택 시트 (봇전은 규칙도 함께 고른다)
private struct DifficultyPicker: View {
    let title: String
    var showRule: Bool = false
    let onPick: (Difficulty, RaceRule) -> Void

    @State private var rule: RaceRule = .speed
    private let sheetBackground = Color(red: 0.10, green: 0.11, blue: 0.13)
    private let accent = Color(red: 0.20, green: 0.62, blue: 0.50)

    var body: some View {
        VStack(spacing: 0) {
            VStack(spacing: 4) {
                Text(title)
                    .font(.system(size: 18, weight: .bold))
                    .foregroundColor(.white)
                Text(showRule ? "규칙과 난이도를 선택하세요" : "난이도를 선택하세요")
                    .font(.system(size: 13))
                    .foregroundColor(Color(white: 0.55))
            }
            .padding(.top, 22)
            .padding(.bottom, 16)

            if showRule {
                rulePicker
                    .padding(.horizontal, 20)
                    .padding(.bottom, 14)
            }

            VStack(spacing: 10) {
                ForEach(Difficulty.allCases) { d in
                    Button {
                        Haptics.tap()
                        onPick(d, rule)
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

    /// 승리 규칙 선택 (스피드 / 지뢰 대결)
    private var rulePicker: some View {
        HStack(spacing: 8) {
            ForEach([RaceRule.speed, RaceRule.score], id: \.rawValue) { r in
                Button {
                    Haptics.tap()
                    rule = r
                } label: {
                    VStack(spacing: 3) {
                        Text(r.title)
                            .font(.system(size: 14, weight: .bold))
                        Text(r.subtitle)
                            .font(.system(size: 10, weight: .medium))
                            .opacity(0.85)
                    }
                    .foregroundColor(rule == r ? .white : Color(white: 0.6))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 10)
                    .background(RoundedRectangle(cornerRadius: 10)
                        .fill(rule == r ? accent : Color(white: 0.16)))
                }
                .buttonStyle(.plain)
            }
        }
    }
}

/// 친구와 대전 — 방 만들기(코드 발급) / 코드로 참가 선택 시트
private struct FriendRoomSheet: View {
    let onHost: (Difficulty, RaceRule) -> Void
    let onJoin: (String) -> Void

    @State private var code = ""
    @State private var rule: RaceRule = .speed
    private let sheetBackground = Color(red: 0.10, green: 0.11, blue: 0.13)
    private let accent = Color(red: 0.55, green: 0.35, blue: 0.85)
    private var normalized: String { RoomCode.normalize(code) }

    var body: some View {
        ScrollView(showsIndicators: false) {
            VStack(spacing: 24) {
                header
                hostSection
                divider
                joinSection
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 20)
            .padding(.top, 22)
            .padding(.bottom, 28)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(sheetBackground.ignoresSafeArea())
        .preferredColorScheme(.dark)
    }

    private var header: some View {
        VStack(spacing: 4) {
            Text("친구와 대전")
                .font(.system(size: 18, weight: .bold))
                .foregroundColor(.white)
            Text("방을 만들어 코드를 공유하거나, 받은 코드로 참가하세요")
                .font(.system(size: 13))
                .foregroundColor(Color(white: 0.55))
                .multilineTextAlignment(.center)
        }
    }

    // MARK: 방 만들기

    private var hostSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            sectionLabel("방 만들기", systemImage: "plus.circle.fill")
            rulePicker
            ForEach(Difficulty.allCases) { d in
                Button {
                    Haptics.tap()
                    onHost(d, rule)
                } label: {
                    HStack {
                        Text(d.rawValue)
                            .font(.system(size: 16, weight: .bold))
                            .foregroundColor(.white)
                        Spacer()
                        Text("\(d.rows)×\(d.cols) · 지뢰 \(d.mineCount)")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundColor(Color(white: 0.55))
                        Image(systemName: "chevron.right")
                            .font(.system(size: 12, weight: .bold))
                            .foregroundColor(Color(white: 0.4))
                            .padding(.leading, 4)
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 13)
                    .background(RoundedRectangle(cornerRadius: 12).fill(Color(white: 0.16)))
                }
                .buttonStyle(.plain)
            }
        }
    }

    // MARK: 코드로 참가

    private var joinSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            sectionLabel("코드로 참가", systemImage: "arrow.right.circle.fill")
            TextField("", text: Binding(get: { code }, set: { code = RoomCode.normalize($0) }),
                      prompt: Text("방 코드 입력 (예: ABC234)").foregroundColor(Color(white: 0.4)))
                .font(.system(size: 20, weight: .bold, design: .monospaced))
                .foregroundColor(.white)
                .tracking(4)
                .autocorrectionDisabled()
                .textInputAutocapitalization(.characters)
                .padding(.horizontal, 14)
                .padding(.vertical, 14)
                .background(RoundedRectangle(cornerRadius: 12).fill(Color(white: 0.16)))

            Button {
                Haptics.tap()
                onJoin(normalized)
            } label: {
                Text("참가하기")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundColor(.white)
                    .frame(maxWidth: .infinity).frame(height: 50)
                    .background(RoundedRectangle(cornerRadius: 12)
                        .fill(normalized.count >= 4 ? accent : Color(white: 0.2)))
            }
            .buttonStyle(.plain)
            .disabled(normalized.count < 4)
        }
    }

    /// 승리 규칙 선택 (스피드 / 지뢰 사냥)
    private var rulePicker: some View {
        HStack(spacing: 8) {
            ForEach([RaceRule.speed, RaceRule.score], id: \.rawValue) { r in
                Button {
                    Haptics.tap()
                    rule = r
                } label: {
                    VStack(spacing: 3) {
                        Text(r.title)
                            .font(.system(size: 14, weight: .bold))
                        Text(r.subtitle)
                            .font(.system(size: 10, weight: .medium))
                            .opacity(0.85)
                    }
                    .foregroundColor(rule == r ? .white : Color(white: 0.6))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 10)
                    .background(RoundedRectangle(cornerRadius: 10)
                        .fill(rule == r ? accent : Color(white: 0.16)))
                }
                .buttonStyle(.plain)
            }
        }
    }

    private func sectionLabel(_ text: String, systemImage: String) -> some View {
        Label(text, systemImage: systemImage)
            .font(.system(size: 14, weight: .bold))
            .foregroundColor(.white)
    }

    private var divider: some View {
        Rectangle().fill(Color(white: 0.2)).frame(height: 1)
    }
}

#Preview {
    RootView()
        .preferredColorScheme(.dark)
}
