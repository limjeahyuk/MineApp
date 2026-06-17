import SwiftUI

/// 홈에서 시작할 수 있는 게임 종류 (난이도 포함)
enum GameLaunch: Identifiable {
    case solo(Difficulty)
    case quickRace(Difficulty, RaceRule)     // 자동 대기열 매칭 (규칙 선택)
    case bot(Difficulty, RaceRule)           // 봇과 대전 (규칙 선택)
    case hostRoom(Difficulty, RaceRule)      // 방 만들기(코드 발급, 규칙 선택)
    case joinRoom(code: String)              // 코드로 참가

    var id: String {
        switch self {
        case .solo(let d):         return "solo-\(d.rawValue)"
        case .quickRace(let d, let r): return "quick-\(d.rawValue)-\(r.rawValue)"
        case .bot(let d, let r):   return "bot-\(d.rawValue)-\(r.rawValue)"
        case .hostRoom(let d, let r): return "host-\(d.rawValue)-\(r.rawValue)"
        case .joinRoom(let c):     return "join-\(c)"
        }
    }

    /// 시작 시 가로 화면이 필요한지(참가는 매칭 전이라 세로로 시작 후 보정).
    var prefersLandscape: Bool {
        switch self {
        case .solo(let d), .quickRace(let d, _), .bot(let d, _), .hostRoom(let d, _):
            return d.prefersLandscape
        case .joinRoom:
            return false
        }
    }
}

/// 앱 루트 — 시작 페이지와 각 게임 화면(혼자·대전·멀티)을 전환한다.
struct RootView: View {
    @State private var launch: GameLaunch? = nil
    /// 사용자가 고른 화면 테마. 루트에서 적용하면 시트를 포함한 앱 전체에 반영된다.
    @ObservedObject private var theme = ThemeManager.shared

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
        // system이면 nil → 기기 설정을 따르고, light/dark면 그 모드로 고정한다.
        .preferredColorScheme(theme.mode.colorScheme)
    }

    @ViewBuilder
    private func gameView(for launch: GameLaunch) -> some View {
        switch launch {
        case .solo(let d):
            ContentView(initialDifficulty: d, onHome: goHome)
        case .quickRace(let d, let rule):
            MultiplayerView(mode: .quick(d, rule), onClose: goHome)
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

/// 시작 페이지 — 솔로 / 멀티 두 갈래로만 나눠 깔끔하게 시작한다.
/// 솔로를 누르면 난이도 선택 시트, 멀티를 누르면 대전 메뉴 시트가 뜬다.
struct StartView: View {
    let onLaunch: (GameLaunch) -> Void

    /// 솔로 난이도 선택 시트 표시 여부
    @State private var showSolo = false
    /// 멀티 메뉴(레이스·봇·친구) 시트 표시 여부
    @State private var showMulti = false
    /// 랭킹 화면 표시 여부
    @State private var showRanking = false
    /// 공략 튜토리얼 시트 표시 여부
    @State private var showTutorial = false
    /// 내 정보 시트 표시 여부
    @State private var showProfile = false
    /// 환경설정 시트 표시 여부
    @State private var showSettings = false

    private let appBackground = Theme.bg
    private let contentMaxWidth: CGFloat = 460

    var body: some View {
        GeometryReader { geo in
            ScrollView(showsIndicators: false) {
                VStack(spacing: 16) {
                    titleBlock
                        .padding(.bottom, 24)
                    modeCards
                    iconRow
                }
                .frame(maxWidth: contentMaxWidth)
                .padding(.horizontal, 20)
                .padding(.vertical, 24)
                .frame(maxWidth: .infinity)
                // 콘텐츠를 화면 세로 중앙에 정렬한다(짧으면 가운데, 길면 스크롤).
                .frame(minHeight: geo.size.height)
            }
        }
        .background(appBackground.ignoresSafeArea())
        .sheet(isPresented: $showProfile) {
            ProfileView(onClose: { showProfile = false })
        }
        .sheet(isPresented: $showSettings) {
            SettingsView(onClose: { showSettings = false })
        }
        .sheet(isPresented: $showSolo) {
            DifficultyPicker(title: "솔로 플레이") { d in
                showSolo = false
                onLaunch(.solo(d))
            }
            .presentationDetents([.medium, .large])
            .presentationDragIndicator(.visible)
        }
        .sheet(isPresented: $showMulti) {
            MultiMenuSheet { launch in
                showMulti = false
                onLaunch(launch)
            }
            .presentationDetents([.large])
            .presentationDragIndicator(.visible)
        }
        .sheet(isPresented: $showRanking) {
            RankingView(onClose: { showRanking = false })
        }
        .sheet(isPresented: $showTutorial) {
            TutorialView(onClose: { showTutorial = false })
        }
    }

    // MARK: 메인 — 솔로 / 멀티 카드

    private var modeCards: some View {
        VStack(spacing: 12) {
            modeCard(
                emoji: "🎯",
                title: "솔로 플레이",
                subtitle: "초급 · 중급 · 고급 난이도 도전",
                color: Color(red: 0.25, green: 0.55, blue: 0.95)
            ) { showSolo = true }

            modeCard(
                emoji: "🏁",
                title: "멀티 플레이",
                subtitle: "실시간 레이스 · 봇 대전 · 친구 초대",
                color: Color(red: 0.20, green: 0.62, blue: 0.50)
            ) { showMulti = true }
        }
    }

    private func modeCard(emoji: String, title: String, subtitle: String,
                          color: Color, action: @escaping () -> Void) -> some View {
        Button {
            Haptics.tap()
            action()
        } label: {
            HStack(spacing: 16) {
                ZStack {
                    RoundedRectangle(cornerRadius: 16)
                        .fill(color.opacity(0.20))
                        .frame(width: 60, height: 60)
                    Text(emoji).font(.system(size: 30))
                }
                VStack(alignment: .leading, spacing: 4) {
                    Text(title)
                        .font(.system(size: 20, weight: .bold))
                        .foregroundColor(Theme.text)
                    Text(subtitle)
                        .font(.system(size: 13, weight: .medium))
                        .foregroundColor(Theme.textSecondary)
                }
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.system(size: 15, weight: .bold))
                    .foregroundColor(Theme.textTertiary)
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 20)
            .background(
                RoundedRectangle(cornerRadius: 18)
                    .fill(Theme.fill)
                    .overlay(RoundedRectangle(cornerRadius: 18)
                        .stroke(color.opacity(0.4), lineWidth: 1))
            )
        }
        .buttonStyle(.plain)
    }

    // MARK: 아이콘 행 — 랭킹 / 내정보 / 환경설정

    private var iconRow: some View {
        HStack(spacing: 12) {
            iconButton(systemName: "book.fill", label: "가이드") { showTutorial = true }
            iconButton(systemName: "trophy.fill", label: "랭킹") { showRanking = true }
            iconButton(systemName: "person.fill", label: "내 정보") { showProfile = true }
            iconButton(systemName: "gearshape.fill", label: "설정") { showSettings = true }
        }
        .padding(.top, 4)
    }

    private func iconButton(systemName: String, label: String, action: @escaping () -> Void) -> some View {
        Button {
            Haptics.tap()
            action()
        } label: {
            VStack(spacing: 6) {
                Image(systemName: systemName)
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundColor(Theme.textSecondary)
                    .frame(width: 46, height: 46)
                    .background(Circle().fill(Theme.fill))
                Text(label)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundColor(Theme.textSecondary)
            }
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(.plain)
    }

    // MARK: 타이틀

    private var titleBlock: some View {
        VStack(spacing: 8) {
            Text("💣").font(.system(size: 52))
            Text("지뢰 찾기")
                .font(.system(size: 30, weight: .heavy, design: .rounded))
                .foregroundColor(Theme.text)
            Text("플레이 모드를 선택하세요")
                .font(.system(size: 14, weight: .medium))
                .foregroundColor(Theme.textSecondary)
        }
    }
}

/// 멀티 메뉴 시트 — 멀티 카드를 누르면 뜬다.
/// 세 모드(레이스·봇·친구)가 공유하는 설정(종류·난이도)을 위쪽에서 먼저 고르고,
/// 아래에서 어떤 방식으로 대전할지 선택한다.
private struct MultiMenuSheet: View {
    let onLaunch: (GameLaunch) -> Void

    /// 세 모드 공통 설정 — 위쪽에서 먼저 고른다.
    @State private var rule: RaceRule = .speed
    @State private var difficulty: Difficulty = .intermediate
    /// 친구와 함께(방 만들기 / 코드로 참가) 시트 표시 여부
    @State private var showFriend = false

    private let sheetBackground = Theme.surface
    private let accent = Color(red: 0.20, green: 0.62, blue: 0.50)

    /// 곧장 시작하는 대전 방식(레이스 / 봇). 둘 다 위에서 고른 설정으로 시작한다.
    enum Mode: Int, Identifiable, CaseIterable {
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
            case .multiplayer: return "실시간 상대 매칭"
            case .bot:         return "오프라인 봇 대전"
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
                header
                settingsSection
                divider
                modeSection
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 20)
            .padding(.top, 22)
            .padding(.bottom, 28)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(sheetBackground.ignoresSafeArea())
        .sheet(isPresented: $showFriend) {
            FriendRoomSheet(
                difficulty: difficulty,
                rule: rule,
                onHost: { showFriend = false; onLaunch(.hostRoom(difficulty, rule)) },
                onJoin: { code in showFriend = false; onLaunch(.joinRoom(code: code)) }
            )
            .presentationDetents([.large])
            .presentationDragIndicator(.visible)
        }
    }

    private var header: some View {
        VStack(spacing: 4) {
            Text("멀티 플레이")
                .font(.system(size: 18, weight: .bold))
                .foregroundColor(Theme.text)
            Text("설정을 고른 뒤 대전 방식을 선택하세요")
                .font(.system(size: 13))
                .foregroundColor(Theme.textSecondary)
        }
    }

    // MARK: 설정 — 종류 / 난이도 (세 모드 공통)

    private var settingsSection: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 8) {
                settingLabel("종류")
                rulePicker
            }
            VStack(alignment: .leading, spacing: 8) {
                settingLabel("난이도")
                difficultyPicker
            }
        }
    }

    private func settingLabel(_ text: String) -> some View {
        HStack {
            Text(text)
                .font(.system(size: 13, weight: .semibold))
                .foregroundColor(Theme.textSecondary)
            Spacer()
        }
    }

    /// 승리 규칙 선택 (스피드 / 지뢰 대결 / 합동)
    private var rulePicker: some View {
        HStack(spacing: 8) {
            ForEach(RaceRule.allCases, id: \.rawValue) { r in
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
                            .lineLimit(2)
                            .multilineTextAlignment(.center)
                            .minimumScaleFactor(0.8)
                    }
                    .foregroundColor(rule == r ? .white : Theme.textSecondary)
                    .frame(maxWidth: .infinity, minHeight: 58)
                    .padding(.vertical, 10)
                    .background(RoundedRectangle(cornerRadius: 10)
                        .fill(rule == r ? accent : Theme.fill))
                }
                .buttonStyle(.plain)
            }
        }
    }

    /// 난이도 선택 (초급 / 중급 / 고급 / 최고급)
    private var difficultyPicker: some View {
        HStack(spacing: 8) {
            ForEach(Difficulty.allCases) { d in
                Button {
                    Haptics.tap()
                    difficulty = d
                } label: {
                    VStack(spacing: 3) {
                        Text(d.rawValue)
                            .font(.system(size: 14, weight: .bold))
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                        Text("\(d.rows)×\(d.cols)")
                            .font(.system(size: 10, weight: .medium))
                            .opacity(0.85)
                            .minimumScaleFactor(0.8)
                    }
                    .foregroundColor(difficulty == d ? .white : Theme.textSecondary)
                    .frame(maxWidth: .infinity, minHeight: 52)
                    .padding(.vertical, 8)
                    .background(RoundedRectangle(cornerRadius: 10)
                        .fill(difficulty == d ? accent : Theme.fill))
                }
                .buttonStyle(.plain)
            }
        }
    }

    private var divider: some View {
        Rectangle().fill(Theme.fillElevated).frame(height: 1)
    }

    // MARK: 대전 방식 — 레이스 / 봇 / 친구 (위에서 고른 설정으로 시작)

    private var modeSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            settingLabel("대전 방식")
            HStack(spacing: 10) {
                modeButton(.multiplayer)
                modeButton(.bot)
            }
            friendButton
        }
    }

    private func modeButton(_ mode: Mode) -> some View {
        Button {
            Haptics.tap()
            switch mode {
            case .multiplayer: onLaunch(.quickRace(difficulty, rule))
            case .bot:         onLaunch(.bot(difficulty, rule))
            }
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
                    .foregroundColor(.white.opacity(0.9))
            }
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity)
            .frame(height: 104)
            .background(RoundedRectangle(cornerRadius: 16).fill(mode.color))
        }
        .buttonStyle(.plain)
    }

    /// 방 코드로 친구를 초대하거나, 받은 코드로 참가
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
                    Text("친구와 함께")
                        .font(.system(size: 15, weight: .bold))
                        .foregroundColor(.white)
                    Text("방 코드로 초대하거나 참가")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundColor(.white.opacity(0.9))
                }
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundColor(.white.opacity(0.9))
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 14)
            .background(RoundedRectangle(cornerRadius: 16).fill(Color(red: 0.55, green: 0.35, blue: 0.85)))
        }
        .buttonStyle(.plain)
    }
}

/// 솔로 플레이 시작 전 난이도 선택 시트
private struct DifficultyPicker: View {
    let title: String
    let onPick: (Difficulty) -> Void

    private let sheetBackground = Theme.surface

    var body: some View {
        VStack(spacing: 0) {
            VStack(spacing: 4) {
                Text(title)
                    .font(.system(size: 18, weight: .bold))
                    .foregroundColor(Theme.text)
                Text("난이도를 선택하세요")
                    .font(.system(size: 13))
                    .foregroundColor(Theme.textSecondary)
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
                                .foregroundColor(Theme.text)
                            Spacer()
                            Text("\(d.rows)×\(d.cols) · 지뢰 \(d.mineCount)")
                                .font(.system(size: 13, weight: .medium))
                                .foregroundColor(Theme.textSecondary)
                            Image(systemName: "chevron.right")
                                .font(.system(size: 13, weight: .bold))
                                .foregroundColor(Theme.textTertiary)
                                .padding(.leading, 4)
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 15)
                        .background(RoundedRectangle(cornerRadius: 12).fill(Theme.fill))
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 20)

            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(sheetBackground.ignoresSafeArea())
    }
}

/// 친구와 함께 — 위에서 고른 설정(종류·난이도)으로 방을 만들거나, 받은 코드로 참가하는 시트.
/// 설정은 멀티 메뉴 위쪽에서 이미 골랐으므로 여기선 다시 묻지 않는다.
private struct FriendRoomSheet: View {
    let difficulty: Difficulty
    let rule: RaceRule
    let onHost: () -> Void
    let onJoin: (String) -> Void

    @State private var code = ""
    private let sheetBackground = Theme.surface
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
    }

    private var header: some View {
        VStack(spacing: 4) {
            Text("친구와 함께")
                .font(.system(size: 18, weight: .bold))
                .foregroundColor(Theme.text)
            Text("방을 만들어 코드를 공유하거나, 받은 코드로 참가하세요")
                .font(.system(size: 13))
                .foregroundColor(Theme.textSecondary)
                .multilineTextAlignment(.center)
        }
    }

    // MARK: 방 만들기 — 위에서 고른 설정으로

    private var hostSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            sectionLabel("방 만들기", systemImage: "plus.circle.fill")
            Button {
                Haptics.tap()
                onHost()
            } label: {
                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("\(rule.title) · \(difficulty.rawValue)")
                            .font(.system(size: 16, weight: .bold))
                            .foregroundColor(.white)
                        Text("이 설정으로 방을 만들고 코드를 발급해요")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundColor(.white.opacity(0.9))
                    }
                    Spacer()
                    Image(systemName: "chevron.right")
                        .font(.system(size: 14, weight: .bold))
                        .foregroundColor(.white.opacity(0.9))
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 14)
                .background(RoundedRectangle(cornerRadius: 12).fill(accent))
            }
            .buttonStyle(.plain)
        }
    }

    // MARK: 코드로 참가

    private var joinSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            sectionLabel("코드로 참가", systemImage: "arrow.right.circle.fill")
            Text("참가는 방을 만든 사람의 설정을 따라요")
                .font(.system(size: 11))
                .foregroundColor(Theme.textTertiary)
            TextField("", text: Binding(get: { code }, set: { code = RoomCode.normalize($0) }),
                      prompt: Text("방 코드 입력 (예: ABC234)").foregroundColor(Theme.textTertiary))
                .font(.system(size: 20, weight: .bold, design: .monospaced))
                .foregroundColor(Theme.text)
                .tracking(4)
                .autocorrectionDisabled()
                .textInputAutocapitalization(.characters)
                .padding(.horizontal, 14)
                .padding(.vertical, 14)
                .background(RoundedRectangle(cornerRadius: 12).fill(Theme.fill))

            Button {
                Haptics.tap()
                onJoin(normalized)
            } label: {
                Text("참가하기")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundColor(.white)
                    .frame(maxWidth: .infinity).frame(height: 50)
                    .background(RoundedRectangle(cornerRadius: 12)
                        .fill(normalized.count >= 4 ? accent : Theme.fillElevated))
            }
            .buttonStyle(.plain)
            .disabled(normalized.count < 4)
        }
    }

    private func sectionLabel(_ text: String, systemImage: String) -> some View {
        Label(text, systemImage: systemImage)
            .font(.system(size: 14, weight: .bold))
            .foregroundColor(Theme.text)
    }

    private var divider: some View {
        Rectangle().fill(Theme.fillElevated).frame(height: 1)
    }
}

// MARK: - 내 정보

/// 내 정보 시트 — 닉네임 + 난이도별 솔로 최고 기록·클리어 횟수(로컬).
private struct ProfileView: View {
    let onClose: () -> Void
    @ObservedObject private var store = RankingStore.shared

    private let sheetBackground = Theme.surface

    var body: some View {
        NavigationStack {
            ScrollView(showsIndicators: false) {
                VStack(spacing: 18) {
                    profileHeader
                    recordList
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 20)
                .padding(.top, 20)
                .padding(.bottom, 28)
            }
            .frame(maxWidth: .infinity)
            .background(sheetBackground.ignoresSafeArea())
            .navigationTitle("내 정보")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("닫기") { onClose() }
                }
            }
        }
    }

    private var profileHeader: some View {
        VStack(spacing: 10) {
            ZStack {
                Circle().fill(Theme.fill).frame(width: 72, height: 72)
                Image(systemName: "person.fill")
                    .font(.system(size: 32, weight: .semibold))
                    .foregroundColor(Theme.text)
            }
            Text(store.nickname)
                .font(.system(size: 20, weight: .bold))
                .foregroundColor(Theme.text)
            Text("닉네임은 환경설정에서 변경할 수 있어요")
                .font(.system(size: 12))
                .foregroundColor(Theme.textSecondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 8)
    }

    private var recordList: some View {
        VStack(spacing: 10) {
            HStack {
                Text("난이도별 기록")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(Theme.textSecondary)
                Spacer()
            }
            ForEach(Difficulty.allCases) { d in
                HStack(spacing: 12) {
                    Text(d.rawValue)
                        .font(.system(size: 16, weight: .bold))
                        .foregroundColor(Theme.text)
                    Spacer()
                    VStack(alignment: .trailing, spacing: 2) {
                        if let best = store.bestLocal(d) {
                            Text("최고 \(best)초")
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundColor(Theme.text)
                        } else {
                            Text("기록 없음")
                                .font(.system(size: 14, weight: .medium))
                                .foregroundColor(Theme.textTertiary)
                        }
                        Text("클리어 \(store.countLocal(d))회")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundColor(Theme.textSecondary)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 14)
                .background(RoundedRectangle(cornerRadius: 12).fill(Theme.fill))
            }
        }
    }
}

// MARK: - 환경설정

/// 환경설정 시트 — 닉네임 변경 + 햅틱(진동) on/off.
private struct SettingsView: View {
    let onClose: () -> Void
    @ObservedObject private var store = RankingStore.shared
    @ObservedObject private var theme = ThemeManager.shared

    @State private var nicknameDraft = ""
    @State private var hapticsOn = Haptics.isEnabled

    private let sheetBackground = Theme.surface
    private let accent = Color(red: 0.25, green: 0.55, blue: 0.95)

    var body: some View {
        NavigationStack {
            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 20) {
                    nicknameSection
                    themeSection
                    hapticsSection
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 20)
                .padding(.top, 20)
                .padding(.bottom, 28)
            }
            .frame(maxWidth: .infinity)
            .background(sheetBackground.ignoresSafeArea())
            .navigationTitle("환경설정")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("닫기") { commit(); onClose() }
                }
            }
        }
        .onAppear { nicknameDraft = store.nickname }
    }

    private var nicknameSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("닉네임")
                .font(.system(size: 13, weight: .semibold))
                .foregroundColor(Theme.textSecondary)
            TextField("", text: $nicknameDraft,
                      prompt: Text("닉네임 입력").foregroundColor(Theme.textTertiary))
                .font(.system(size: 17, weight: .semibold))
                .foregroundColor(Theme.text)
                .autocorrectionDisabled()
                .submitLabel(.done)
                .onSubmit { commit() }
                .padding(.horizontal, 14)
                .padding(.vertical, 14)
                .background(RoundedRectangle(cornerRadius: 12).fill(Theme.fill))
            Text("랭킹에 표시되는 이름이에요 (최대 16자)")
                .font(.system(size: 11))
                .foregroundColor(Theme.textTertiary)
        }
    }

    /// 화면 테마(시스템/라이트/다크) 선택. 고르면 즉시 반영되고 이후로 고정된다.
    private var themeSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("화면 테마")
                .font(.system(size: 13, weight: .semibold))
                .foregroundColor(Theme.textSecondary)
            HStack(spacing: 8) {
                ForEach(ThemeMode.allCases) { mode in
                    Button {
                        Haptics.tap()
                        theme.mode = mode
                    } label: {
                        VStack(spacing: 6) {
                            Image(systemName: mode.icon)
                                .font(.system(size: 18, weight: .semibold))
                            Text(mode.label)
                                .font(.system(size: 13, weight: .bold))
                        }
                        .foregroundColor(theme.mode == mode ? .white : Theme.textSecondary)
                        .frame(maxWidth: .infinity, minHeight: 66)
                        .background(RoundedRectangle(cornerRadius: 12)
                            .fill(theme.mode == mode ? accent : Theme.fill))
                    }
                    .buttonStyle(.plain)
                }
            }
            Text("시스템은 기기 설정을 따르고, 라이트·다크는 그 모드로 고정돼요")
                .font(.system(size: 11))
                .foregroundColor(Theme.textTertiary)
        }
    }

    private var hapticsSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("게임")
                .font(.system(size: 13, weight: .semibold))
                .foregroundColor(Theme.textSecondary)
            Toggle(isOn: $hapticsOn) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("진동(햅틱)")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundColor(Theme.text)
                    Text("칸 열기·깃발·결과 시 진동")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundColor(Theme.textSecondary)
                }
            }
            .tint(accent)
            .onChange(of: hapticsOn) { _, on in Haptics.isEnabled = on }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .background(RoundedRectangle(cornerRadius: 12).fill(Theme.fill))
        }
    }

    /// 닉네임 변경 반영 (공백 제거 + 16자 제한, 비어 있으면 무시).
    private func commit() {
        let trimmed = nicknameDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        let capped = String(trimmed.prefix(16))
        if capped != store.nickname { store.nickname = capped }
    }
}

#Preview {
    RootView()
}
