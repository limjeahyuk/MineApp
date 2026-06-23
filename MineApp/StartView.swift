import SwiftUI
import AuthenticationServices

/// 홈에서 시작할 수 있는 게임 종류 (난이도 포함)
enum GameLaunch: Identifiable {
    case solo(Difficulty)
    case quickRace(Difficulty, RaceRule)     // 자동 대기열 매칭 (규칙 선택)
    case bot(Difficulty, RaceRule)           // 봇과 대전 (규칙 선택)
    case hostRoom(Difficulty, RaceRule)      // 방 만들기(코드 발급, 규칙 선택)
    case joinRoom(code: String)              // 코드로 참가
    case treasureSolo                        // 보물찾기 혼자 연습
    case treasureOnline(TreasureRaceEntry)   // 보물찾기 온라인(랜덤·방 만들기·코드 참가)
    case touchOnline(TouchEntry)             // "너에게 닿기를" 협동(랜덤·방 만들기·코드 참가)

    var id: String {
        switch self {
        case .solo(let d):         return "solo-\(d.rawValue)"
        case .quickRace(let d, let r): return "quick-\(d.rawValue)-\(r.rawValue)"
        case .bot(let d, let r):   return "bot-\(d.rawValue)-\(r.rawValue)"
        case .hostRoom(let d, let r): return "host-\(d.rawValue)-\(r.rawValue)"
        case .joinRoom(let c):     return "join-\(c)"
        case .treasureSolo:        return "treasure-solo"
        case .treasureOnline(let e):
            switch e {
            case .quick:        return "treasure-quick"
            case .host:         return "treasure-host"
            case .join(let c):  return "treasure-join-\(c)"
            }
        case .touchOnline(let e):
            switch e {
            case .quick:        return "touch-quick"
            case .host:         return "touch-host"
            case .join(let c):  return "touch-join-\(c)"
            }
        }
    }

    /// 시작 시 가로 화면이 필요한지(참가는 매칭 전이라 세로로 시작 후 보정).
    /// 보물찾기는 정사각 보드라 항상 세로다.
    var prefersLandscape: Bool {
        switch self {
        case .solo(let d), .quickRace(let d, _), .bot(let d, _), .hostRoom(let d, _):
            return d.prefersLandscape
        case .joinRoom, .treasureSolo, .treasureOnline, .touchOnline:
            return false
        }
    }
}

/// 앱 루트 — 시작 페이지와 각 게임 화면(혼자·대전·멀티)을 전환한다.
struct RootView: View {
    @State private var launch: GameLaunch? = nil
    /// 사용자가 고른 화면 테마. 루트에서 적용하면 시트를 포함한 앱 전체에 반영된다.
    @ObservedObject private var theme = ThemeManager.shared
    /// 적용 중인 색상 테마(스킨). 루트에서 관찰해 시작 시 저장된 테마를 반영하고, 바뀌면 화면을 다시 그린다.
    @ObservedObject private var appTheme = AppThemeManager.shared
    /// 방 초대 딥링크(mineapp://)로 들어온 입장 요청을 받아 해당 방으로 들어간다.
    @ObservedObject private var deepLink = DeepLinkRouter.shared

    var body: some View {
        ZStack {
            if let launch {
                gameView(for: launch)
                    // 딥링크로 다른 방에 들어올 때 화면 정체성을 바꿔 새 매칭이 깨끗하게 시작되게 한다.
                    .id(launch.id)
                    .transition(.opacity)
            } else {
                StartView(onLaunch: start)
                    .transition(.opacity)
            }
        }
        // system이면 nil → 기기 설정을 따르고, light/dark면 그 모드로 고정한다.
        .preferredColorScheme(theme.mode.colorScheme)
        // 콜드 런치: onOpenURL이 화면보다 먼저 도착해 보관해 둔 입장 요청을 소비한다.
        .onAppear(perform: consumePendingDeepLink)
        // 웜 런치(앱 실행 중 링크 탭): 새 입장 요청이 들어오면 소비한다.
        .onChange(of: deepLink.pendingLaunch?.id) { _, _ in consumePendingDeepLink() }
    }

    /// 대기 중인 딥링크 입장 요청이 있으면 해당 방으로 전환하고 비운다.
    private func consumePendingDeepLink() {
        guard let pending = deepLink.pendingLaunch else { return }
        deepLink.pendingLaunch = nil
        start(pending)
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
        case .treasureSolo:
            TreasureView(onClose: goHome)
        case .treasureOnline(let entry):
            TreasureMultiplayerView(entry: entry, onClose: goHome)
        case .touchOnline(let entry):
            TouchMultiplayerView(entry: entry, onClose: goHome)
        }
    }

    /// 난이도에 맞춰 방향을 맞추고 게임 화면으로 전환 (최고급은 세로 기본 + 가로 허용)
    private func start(_ launch: GameLaunch) {
        setAppOrientation(launch.prefersLandscape ? bigBoardOrientations : .portrait)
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
    /// 상점 시트 표시 여부
    @State private var showShop = false
    /// 상점을 열 때 처음 보여줄 탭(코인 칩→충전, 뽑기 카드→뽑기).
    @State private var shopInitialTab: ShopView.Tab = .coins

    /// 코인 잔액을 상단 칩에 실시간으로 보여주려고 관찰한다.
    @ObservedObject private var store = RankingStore.shared

    private let appBackground = Theme.bg
    private let contentMaxWidth: CGFloat = 460
    private let gold = Color(red: 0.95, green: 0.78, blue: 0.30)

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
        // 상단 코인 칩 — 잔액을 보여주고 누르면 상점을 연다(모바일 게임 관례).
        .safeAreaInset(edge: .top) { topBar }
        .background(appBackground.ignoresSafeArea())
        .sheet(isPresented: $showShop) {
            ShopView(initialTab: shopInitialTab, onClose: { showShop = false })
        }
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
                subtitle: "지뢰찾기 · 보물찾기 온라인 대전",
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

    // MARK: 상단 바 — 코인 잔액 / 상점

    /// 화면 맨 위 오른쪽에 떠 있는 코인 칩. 누르면 상점 시트가 열린다.
    private var topBar: some View {
        HStack {
            Spacer()
            Button {
                Haptics.tap()
                shopInitialTab = .coins
                showShop = true
            } label: {
                HStack(spacing: 7) {
                    GoldenMineIcon(size: 17)
                    Text(store.coins.formatted())
                        .font(.system(size: 15, weight: .bold, design: .rounded))
                        .foregroundColor(Theme.text)
                        .contentTransition(.numericText())
                        .animation(.snappy, value: store.coins)
                    Image(systemName: "plus.circle.fill")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundColor(gold)
                }
                .padding(.leading, 14)
                .padding(.trailing, 10)
                .padding(.vertical, 8)
                .background(Capsule().fill(Theme.fill)
                    .overlay(Capsule().stroke(gold.opacity(0.4), lineWidth: 1)))
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 20)
        .padding(.top, 6)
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
/// 위에서 게임(지뢰찾기·보물찾기)을 고르고, 아래에서 그 게임의 대전 방식을 선택한다.
private struct MultiMenuSheet: View {
    let onLaunch: (GameLaunch) -> Void

    /// 어떤 게임으로 대전할지 — 시트 맨 위 스위처에서 고른다.
    enum Game: String, CaseIterable, Identifiable {
        case mine, treasure, touch
        var id: String { rawValue }
        var emoji: String {
            switch self {
            case .mine:     return "💣"
            case .treasure: return "💎"
            case .touch:    return "🤝"
            }
        }
        var title: String {
            switch self {
            case .mine:     return "지뢰찾기"
            case .treasure: return "보물찾기"
            case .touch:    return "너에게 닿기를"
            }
        }
        var tagline: String {
            switch self {
            case .mine:     return "레이스 · 대결 · 협동"
            case .treasure: return "가운데 보물까지 먼저!"
            case .touch:    return "길 뚫어 서로 만나기"
            }
        }
        var accent: Color {
            switch self {
            case .mine:     return Color(red: 0.25, green: 0.55, blue: 0.95)
            case .treasure: return Color(red: 0.95, green: 0.74, blue: 0.24)
            case .touch:    return Color(red: 0.40, green: 0.70, blue: 0.55)
            }
        }
    }

    @State private var game: Game = .mine

    // 지뢰찾기 설정 — 종류 / 난이도
    @State private var rule: RaceRule = .speed
    @State private var difficulty: Difficulty = .intermediate
    /// 코드로 참가 입력값 (두 게임 공용)
    @State private var code = ""
    private var normalizedCode: String { RoomCode.normalize(code) }

    private let sheetBackground = Theme.surface
    private let ruleAccent = Color(red: 0.92, green: 0.32, blue: 0.55)        // 종류 = 핑크
    private let difficultyAccent = Color(red: 0.96, green: 0.74, blue: 0.18)  // 난이도 = 노랑
    private let difficultyText = Color(red: 0.20, green: 0.13, blue: 0.0)     // 노랑 위 글씨(어두운 색)
    private let friendAccent = Color(red: 0.55, green: 0.35, blue: 0.85)
    private let raceColor = Color(red: 0.20, green: 0.55, blue: 0.95)         // 레이스/온라인 = 파랑
    private let botColor = Color(red: 0.20, green: 0.62, blue: 0.50)          // 봇/랜덤 = 초록

    /// 베이스 색을 살짝 밝은→진한으로 흐르는 그라데이션으로 — 버튼에 입체감을 준다.
    private func grad(_ c: Color) -> LinearGradient {
        LinearGradient(colors: [c, c.opacity(0.80)],
                       startPoint: .topLeading, endPoint: .bottomTrailing)
    }

    var body: some View {
        ScrollView(showsIndicators: false) {
            VStack(spacing: 20) {
                header
                gameSwitcher
                Group {
                    switch game {
                    case .mine:     mineSection
                    case .treasure: treasureSection
                    case .touch:    touchSection
                    }
                }
                .transition(.opacity)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 20)
            .padding(.top, 18)
            .padding(.bottom, 30)
            .animation(.easeInOut(duration: 0.22), value: game)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(sheetBackground.ignoresSafeArea())
    }

    private var header: some View {
        VStack(spacing: 5) {
            Text("멀티 플레이")
                .font(.system(size: 22, weight: .heavy, design: .rounded))
                .foregroundColor(Theme.text)
            Text("게임을 고르고 대전 방식을 선택하세요")
                .font(.system(size: 13, weight: .medium))
                .foregroundColor(Theme.textSecondary)
        }
    }

    // MARK: 게임 스위처 — 지뢰찾기 / 보물찾기

    private var gameSwitcher: some View {
        HStack(spacing: 12) {
            ForEach(Game.allCases) { gameTab($0) }
        }
    }

    private func gameTab(_ g: Game) -> some View {
        let selected = g == game
        return Button {
            Haptics.tap()
            game = g
        } label: {
            VStack(spacing: 9) {
                Text(g.emoji)
                    .font(.system(size: 30))
                    .frame(width: 58, height: 58)
                    .background(Circle().fill(selected
                        ? Color.white.opacity(0.22)
                        : g.accent.opacity(0.15)))
                VStack(spacing: 2) {
                    Text(g.title)
                        .font(.system(size: 15, weight: .bold))
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                    Text(g.tagline)
                        .font(.system(size: 11, weight: .medium))
                        .opacity(0.9)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                }
                .foregroundColor(selected ? .white : Theme.textSecondary)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 16)
            .background(
                RoundedRectangle(cornerRadius: 20)
                    .fill(selected ? AnyShapeStyle(grad(g.accent)) : AnyShapeStyle(Theme.fill))
                    .overlay(RoundedRectangle(cornerRadius: 20)
                        .stroke(selected ? Color.clear : Theme.border.opacity(0.5), lineWidth: 1))
                    .shadow(color: selected ? g.accent.opacity(0.40) : .clear, radius: 12, y: 6)
            )
        }
        .buttonStyle(.plain)
    }

    // MARK: 지뢰찾기 — 종류 · 난이도 · 대전 방식

    private var mineSection: some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 9) {
                sectionLabel("종류", accent: ruleAccent)
                rulePicker
            }
            VStack(alignment: .leading, spacing: 9) {
                sectionLabel("난이도", accent: difficultyAccent)
                difficultyPicker
            }
            VStack(alignment: .leading, spacing: 10) {
                sectionLabel("대전 방식", accent: Game.mine.accent)
                HStack(spacing: 10) {
                    tallButton(icon: "person.2.fill", title: "멀티 레이스",
                               subtitle: "실시간 상대 매칭", color: raceColor) {
                        onLaunch(.quickRace(difficulty, rule))
                    }
                    tallButton(icon: "cpu", title: "봇과 대전",
                               subtitle: "오프라인 연습", color: botColor) {
                        onLaunch(.bot(difficulty, rule))
                    }
                }
                actionRow(icon: "person.badge.plus", title: "방 만들기",
                          subtitle: "이 설정으로 코드를 발급해 초대", color: friendAccent) {
                    onLaunch(.hostRoom(difficulty, rule))
                }
                joinRow(accent: friendAccent) {
                    onLaunch(.joinRoom(code: normalizedCode))
                }
            }
        }
    }

    // MARK: 보물찾기 — 온라인 대전 · 혼자 연습

    private var treasureSection: some View {
        VStack(alignment: .leading, spacing: 16) {
            treasureBlurb
            VStack(alignment: .leading, spacing: 10) {
                sectionLabel("대전 방식", accent: Game.treasure.accent)
                actionRow(icon: "bolt.fill", title: "온라인 랜덤 매칭",
                          subtitle: "같은 보드에서 먼저 보물 찾기", color: botColor) {
                    onLaunch(.treasureOnline(.quick))
                }
                actionRow(icon: "person.badge.plus", title: "친구와 방 만들기",
                          subtitle: "코드를 발급해 초대", color: friendAccent) {
                    onLaunch(.treasureOnline(.host))
                }
                joinRow(accent: friendAccent) {
                    onLaunch(.treasureOnline(.join(code: normalizedCode)))
                }
            }
            VStack(alignment: .leading, spacing: 10) {
                sectionLabel("혼자", accent: Theme.textTertiary)
                actionRow(icon: "person.fill", title: "혼자 연습",
                          subtitle: "가운데 보물까지 길 뚫기",
                          color: Game.treasure.accent, filled: false) {
                    onLaunch(.treasureSolo)
                }
            }
        }
    }

    /// 보물찾기 규칙을 한 줄로 안내하는 작은 카드.
    private var treasureBlurb: some View {
        HStack(spacing: 11) {
            Text("💎").font(.system(size: 22))
            Text("지뢰밭을 헤치고 같은 보드의 가운데 보물까지 먼저 도달하면 승리해요.")
                .font(.system(size: 12, weight: .medium))
                .foregroundColor(Theme.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .padding(14)
        .background(RoundedRectangle(cornerRadius: 14).fill(Theme.fill))
    }

    // MARK: 너에게 닿기를 — 협동(랜덤·방 만들기·코드 참가)

    private var touchSection: some View {
        VStack(alignment: .leading, spacing: 16) {
            touchBlurb
            VStack(alignment: .leading, spacing: 10) {
                sectionLabel("함께하기", accent: Game.touch.accent)
                actionRow(icon: "bolt.fill", title: "온라인 랜덤 매칭",
                          subtitle: "길을 뚫어 서로 만나기", color: botColor) {
                    onLaunch(.touchOnline(.quick))
                }
                actionRow(icon: "person.badge.plus", title: "친구와 방 만들기",
                          subtitle: "코드를 발급해 초대", color: friendAccent) {
                    onLaunch(.touchOnline(.host))
                }
                joinRow(accent: friendAccent) {
                    onLaunch(.touchOnline(.join(code: normalizedCode)))
                }
            }
        }
    }

    /// "너에게 닿기를" 규칙을 한 줄로 안내하는 작은 카드.
    private var touchBlurb: some View {
        HStack(spacing: 11) {
            Text("🤝").font(.system(size: 22))
            Text("80×80 보드 양 끝에서 시작해, 안개를 헤치고 길을 뚫어 서로 만나면 둘 다 성공! 걸린 시간이 협동 랭킹에 올라가요.")
                .font(.system(size: 12, weight: .medium))
                .foregroundColor(Theme.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .padding(14)
        .background(RoundedRectangle(cornerRadius: 14).fill(Theme.fill))
    }

    // MARK: 공용 컴포넌트

    private func sectionLabel(_ text: String, accent: Color) -> some View {
        HStack(spacing: 7) {
            Circle().fill(accent).frame(width: 7, height: 7)
            Text(text)
                .font(.system(size: 13, weight: .bold))
                .foregroundColor(Theme.textSecondary)
            Spacer()
        }
    }

    /// 세로로 큰 메인 대전 버튼 (레이스 / 봇) — 둘을 가로로 나란히 둔다.
    private func tallButton(icon: String, title: String, subtitle: String,
                            color: Color, action: @escaping () -> Void) -> some View {
        Button {
            Haptics.tap()
            action()
        } label: {
            VStack(spacing: 9) {
                Image(systemName: icon)
                    .font(.system(size: 20, weight: .semibold))
                    .foregroundColor(.white)
                    .frame(width: 46, height: 46)
                    .background(Circle().fill(Color.white.opacity(0.22)))
                Text(title)
                    .font(.system(size: 14, weight: .bold))
                    .foregroundColor(.white)
                Text(subtitle)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundColor(.white.opacity(0.9))
            }
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity)
            .frame(height: 128)
            .background(RoundedRectangle(cornerRadius: 18).fill(grad(color))
                .shadow(color: color.opacity(0.33), radius: 10, y: 5))
        }
        .buttonStyle(.plain)
    }

    /// 가로로 긴 액션 행 (방 만들기 · 온라인 매칭 · 혼자 연습 등).
    /// filled=false면 채움 대신 테두리 스타일(보조 액션)로.
    private func actionRow(icon: String, title: String, subtitle: String,
                           color: Color, filled: Bool = true,
                           action: @escaping () -> Void) -> some View {
        Button {
            Haptics.tap()
            action()
        } label: {
            HStack(spacing: 13) {
                Image(systemName: icon)
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundColor(filled ? .white : color)
                    .frame(width: 42, height: 42)
                    .background(Circle().fill(filled ? Color.white.opacity(0.22) : color.opacity(0.16)))
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.system(size: 15, weight: .bold))
                        .foregroundColor(filled ? .white : Theme.text)
                    Text(subtitle)
                        .font(.system(size: 11, weight: .medium))
                        .foregroundColor(filled ? .white.opacity(0.9) : Theme.textSecondary)
                }
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundColor(filled ? .white.opacity(0.9) : Theme.textTertiary)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 14)
            .background(
                RoundedRectangle(cornerRadius: 16)
                    .fill(filled ? AnyShapeStyle(grad(color)) : AnyShapeStyle(Theme.fill))
                    .overlay(RoundedRectangle(cornerRadius: 16)
                        .stroke(filled ? Color.clear : color.opacity(0.35), lineWidth: 1))
                    .shadow(color: filled ? color.opacity(0.28) : .clear, radius: 8, y: 4)
            )
        }
        .buttonStyle(.plain)
    }

    /// 코드 입력 + 참가 버튼 (두 게임 공용 — 누른 게임에 맞춰 action을 넘긴다).
    private func joinRow(accent: Color, action: @escaping () -> Void) -> some View {
        HStack(spacing: 8) {
            TextField("", text: Binding(get: { code }, set: { code = RoomCode.normalize($0) }),
                      prompt: Text("코드로 참가 (예: ABC234)").foregroundColor(Theme.textTertiary))
                .font(.system(size: 16, weight: .bold, design: .monospaced))
                .foregroundColor(Theme.text)
                .tracking(3)
                .autocorrectionDisabled()
                .textInputAutocapitalization(.characters)
                .padding(.horizontal, 14)
                .frame(height: 50)
                .background(RoundedRectangle(cornerRadius: 14).fill(Theme.fill))

            Button {
                Haptics.tap()
                action()
            } label: {
                Text("참가")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundColor(.white)
                    .frame(width: 74, height: 50)
                    .background(RoundedRectangle(cornerRadius: 14)
                        .fill(normalizedCode.count >= 4 ? AnyShapeStyle(grad(accent)) : AnyShapeStyle(Theme.fillElevated)))
            }
            .buttonStyle(.plain)
            .disabled(normalizedCode.count < 4)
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
                    .background(RoundedRectangle(cornerRadius: 12)
                        .fill(rule == r ? AnyShapeStyle(grad(ruleAccent)) : AnyShapeStyle(Theme.fill)))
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
                    .foregroundColor(difficulty == d ? difficultyText : Theme.textSecondary)
                    .frame(maxWidth: .infinity, minHeight: 52)
                    .padding(.vertical, 8)
                    .background(RoundedRectangle(cornerRadius: 12)
                        .fill(difficulty == d ? AnyShapeStyle(grad(difficultyAccent)) : AnyShapeStyle(Theme.fill)))
                }
                .buttonStyle(.plain)
            }
        }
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

// MARK: - 내 정보

/// 내 정보 시트 — 닉네임 + 난이도별 솔로 최고 기록·클리어 횟수(로컬).
private struct ProfileView: View {
    let onClose: () -> Void
    @ObservedObject private var store = RankingStore.shared
    @ObservedObject private var appleAuth = AppleAuthService.shared
    @ObservedObject private var googleAuth = GoogleAuthService.shared
    @Environment(\.colorScheme) private var colorScheme

    /// 연동 진행 중 표시.
    @State private var linking = false
    /// 연동 결과 안내 메시지.
    @State private var linkMessage: String?
    /// 닉네임 변경 알럿 표시 여부.
    @State private var editingName = false
    /// 닉네임 변경 입력값.
    @State private var draftName = ""
    /// 계정 삭제 확인 알럿 표시.
    @State private var showDeleteConfirm = false
    /// 계정 삭제 진행 중.
    @State private var deleting = false
    /// 계정 삭제 오류 메시지(있으면 알럿 표시).
    @State private var deleteError: String?

    private let sheetBackground = Theme.surface

    var body: some View {
        NavigationStack {
            ScrollView(showsIndicators: false) {
                VStack(spacing: 18) {
                    profileHeader
                    walletSection
                    recordList
                    accountSection
                    dangerSection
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
            .alert("닉네임 변경", isPresented: $editingName) {
                TextField("닉네임", text: $draftName)
                Button("저장") {
                    let trimmed = draftName.trimmingCharacters(in: .whitespacesAndNewlines)
                    if !trimmed.isEmpty { store.nickname = String(trimmed.prefix(16)) }
                }
                Button("취소", role: .cancel) {}
            } message: {
                Text("랭킹에 표시될 이름이에요 (최대 16자)")
            }
        }
    }

    /// 보유 — 코인 잔액 + 뽑기로 모은 아이템.
    private var walletSection: some View {
        VStack(spacing: 10) {
            HStack {
                Text("보유")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(Theme.textSecondary)
                Spacer()
            }
            HStack(spacing: 10) {
                walletChip(label: "코인", value: store.coins.formatted()) {
                    GoldenMineIcon(size: 24)
                }
                walletChip(label: "자동깃발", value: "\(store.ownedFlags)") {
                    Text("🚩").font(.system(size: 22))
                }
            }
        }
    }

    private func walletChip<Icon: View>(label: String, value: String,
                                        @ViewBuilder icon: () -> Icon) -> some View {
        HStack(spacing: 10) {
            icon()
            VStack(alignment: .leading, spacing: 2) {
                Text(value)
                    .font(.system(size: 17, weight: .heavy, design: .rounded))
                    .foregroundColor(Theme.text)
                Text(label)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundColor(Theme.textSecondary)
            }
            Spacer()
        }
        .padding(.horizontal, 14).padding(.vertical, 12)
        .frame(maxWidth: .infinity)
        .background(RoundedRectangle(cornerRadius: 12).fill(Theme.fill))
    }

    private var profileHeader: some View {
        VStack(spacing: 10) {
            ZStack {
                Circle().fill(Theme.fill).frame(width: 72, height: 72)
                Image(systemName: "person.fill")
                    .font(.system(size: 32, weight: .semibold))
                    .foregroundColor(Theme.text)
            }
            Button {
                draftName = store.nickname
                editingName = true
            } label: {
                HStack(spacing: 6) {
                    Text(store.nickname)
                        .font(.system(size: 20, weight: .bold))
                        .foregroundColor(Theme.text)
                    Image(systemName: "pencil")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundColor(Theme.textSecondary)
                }
            }
            .buttonStyle(.plain)
            Text("닉네임을 눌러 변경할 수 있어요")
                .font(.system(size: 12))
                .foregroundColor(Theme.textSecondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 8)
    }

    // MARK: 계정 연동 (Apple)

    /// 계정 연동 섹션 — 미연동이면 로그인 버튼, 연동됨이면 상태를 보여준다(Apple·Google).
    @ViewBuilder
    private var accountSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("계정 연동")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(Theme.textSecondary)
                Spacer()
            }

            if !appleAuth.isLinked && !googleAuth.isLinked {
                Text("로그인하면 닉네임·기록·전적이 안전하게 보관되어, 기기를 바꿔도 그대로 복구할 수 있어요.")
                    .font(.system(size: 12))
                    .foregroundColor(Theme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            // Apple
            if appleAuth.isLinked {
                linkedRow(title: "Apple 계정 연동됨", subtitle: appleAuth.email)
            } else {
                SignInWithAppleButton(.signIn) { request in
                    appleAuth.configure(request)
                } onCompletion: { result in
                    handleAppleResult(result)
                }
                .signInWithAppleButtonStyle(colorScheme == .dark ? .white : .black)
                .frame(height: 48)
                .clipShape(RoundedRectangle(cornerRadius: 12))
                .disabled(linking)
                .opacity(linking ? 0.6 : 1)
            }

            // Google
            if googleAuth.isLinked {
                linkedRow(title: "Google 계정 연동됨", subtitle: googleAuth.email)
            } else {
                Button { handleGoogleSignIn() } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "globe")
                            .font(.system(size: 18, weight: .bold))
                        Text("Google로 계속하기")
                            .font(.system(size: 17, weight: .semibold))
                    }
                    .frame(maxWidth: .infinity)
                    .frame(height: 48)
                    .foregroundColor(.white)
                    .background(RoundedRectangle(cornerRadius: 12)
                        .fill(Color(red: 0.26, green: 0.52, blue: 0.96)))
                }
                .disabled(linking)
                .opacity(linking ? 0.6 : 1)
            }

            if let linkMessage {
                Text(linkMessage)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundColor(Theme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    /// 연동 완료 상태 행(Apple·Google 공통).
    private func linkedRow(title: String, subtitle: String?) -> some View {
        HStack(spacing: 12) {
            Image(systemName: "checkmark.seal.fill")
                .font(.system(size: 22, weight: .semibold))
                .foregroundColor(.green)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 15, weight: .bold))
                    .foregroundColor(Theme.text)
                Text(subtitle ?? "기기를 바꿔도 기록이 복구돼요")
                    .font(.system(size: 12))
                    .foregroundColor(Theme.textSecondary)
            }
            Spacer()
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 14)
        .background(RoundedRectangle(cornerRadius: 12).fill(Theme.fill))
    }

    /// 연동 결과(Apple·Google 공통) 처리 — 데이터 동기화 + 안내 메시지.
    private func apply(_ outcome: LinkOutcome) async {
        switch outcome {
        case .linked(let uid, let suggestedName):
            await store.syncAfterLink(uid: uid, suggestedName: suggestedName)
            linkMessage = "연동 완료! 이제 기기를 바꿔도 기록이 복구돼요."
        case .switched(let uid, let suggestedName):
            await store.syncAfterLink(uid: uid, suggestedName: suggestedName)
            linkMessage = "기존 계정의 기록을 불러왔어요."
        case .cancelled:
            break
        case .failed(let error):
            linkMessage = "연동에 실패했어요: \(error.localizedDescription)"
        }
    }

    /// Apple 로그인 결과 처리.
    private func handleAppleResult(_ result: Result<ASAuthorization, Error>) {
        linking = true
        linkMessage = nil
        Task {
            await apply(appleAuth.handle(result))
            linking = false
        }
    }

    /// Google 로그인 시작 + 결과 처리.
    private func handleGoogleSignIn() {
        linking = true
        linkMessage = nil
        Task {
            await apply(googleAuth.signIn())
            linking = false
        }
    }

    // MARK: 계정 삭제 (회원탈퇴)

    /// 위험 영역 — 계정과 모든 데이터를 영구 삭제(App Store 필수 기능).
    private var dangerSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Divider().padding(.vertical, 6)
            Button(role: .destructive) {
                Haptics.tap()
                showDeleteConfirm = true
            } label: {
                HStack(spacing: 8) {
                    if deleting {
                        ProgressView().controlSize(.small).tint(.red)
                    } else {
                        Image(systemName: "trash")
                            .font(.system(size: 15, weight: .semibold))
                    }
                    Text(deleting ? "삭제 중…" : "계정 삭제")
                        .font(.system(size: 15, weight: .semibold))
                }
                .foregroundColor(.red)
                .frame(maxWidth: .infinity)
                .frame(height: 48)
                .background(RoundedRectangle(cornerRadius: 12).fill(Color.red.opacity(0.10)))
            }
            .buttonStyle(.plain)
            .disabled(deleting)
            Text("계정과 모든 기록·전적·코인·아이템이 영구 삭제되며 되돌릴 수 없어요.")
                .font(.system(size: 11))
                .foregroundColor(Theme.textTertiary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .alert("계정을 삭제할까요?", isPresented: $showDeleteConfirm) {
            Button("삭제", role: .destructive) { performDelete() }
            Button("취소", role: .cancel) {}
        } message: {
            Text("계정과 모든 데이터(닉네임·기록·전적·코인·아이템)가 영구 삭제됩니다. 이 작업은 되돌릴 수 없어요.")
        }
        .alert("알림", isPresented: Binding(
            get: { deleteError != nil },
            set: { if !$0 { deleteError = nil } }
        )) {
            Button("확인", role: .cancel) {}
        } message: {
            Text(deleteError ?? "")
        }
    }

    /// 계정 삭제 실행 — 연동 계정이면 본인 확인을 거친다. 성공하면 시트를 닫고 새 상태로 복귀.
    private func performDelete() {
        deleting = true
        Task {
            do {
                try await AccountDeletionService.shared.deleteAccount()
                deleting = false
                onClose()
            } catch {
                deleting = false
                deleteError = error.localizedDescription
            }
        }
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

/// 환경설정 시트 — 화면 테마 + 공용 햅틱·깃발 진동 on/off.
private struct SettingsView: View {
    let onClose: () -> Void
    @ObservedObject private var theme = ThemeManager.shared
    /// 적용 중인 색상 테마. 바뀌면 시트 배경까지 즉시 다시 그리도록 관찰한다.
    @ObservedObject private var appTheme = AppThemeManager.shared

    @State private var hapticsOn = Haptics.isEnabled
    @State private var flagHapticsOn = Haptics.isFlagEnabled

    private let sheetBackground = Theme.surface
    private let accent = Color(red: 0.25, green: 0.55, blue: 0.95)

    var body: some View {
        NavigationStack {
            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 20) {
                    themeSection
                    ColorThemeGallery()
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
                    Button("닫기") { onClose() }
                }
            }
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
            hapticToggle(isOn: $hapticsOn,
                         title: "진동(햅틱)",
                         subtitle: "칸 열기·결과 시 진동") { Haptics.isEnabled = $0 }
            hapticToggle(isOn: $flagHapticsOn,
                         title: "깃발 꽂으면 진동",
                         subtitle: "깃발을 꽂거나 뺄 때 진동") { Haptics.isFlagEnabled = $0 }
        }
    }

    /// 햅틱 토글 한 줄 — 제목/부제 + on/off 저장 콜백.
    private func hapticToggle(isOn: Binding<Bool>,
                              title: String,
                              subtitle: String,
                              onChange: @escaping (Bool) -> Void) -> some View {
        Toggle(isOn: isOn) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundColor(Theme.text)
                Text(subtitle)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundColor(Theme.textSecondary)
            }
        }
        .tint(accent)
        .onChange(of: isOn.wrappedValue) { _, on in onChange(on) }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(RoundedRectangle(cornerRadius: 12).fill(Theme.fill))
    }
}

// MARK: - 색상 테마 갤러리

/// 색상 테마(스킨) 갤러리 — 보유한 테마는 탭으로 바로 적용하고, 미보유는 1000코인에 구매한다.
/// 보유 여부·코인은 `RankingStore`, 적용 중인 테마는 `AppThemeManager`에서 읽는다.
private struct ColorThemeGallery: View {
    @ObservedObject private var store = RankingStore.shared
    @ObservedObject private var appTheme = AppThemeManager.shared
    /// 구매 확인을 기다리는 테마(있으면 확인 다이얼로그 표시).
    @State private var pending: ColorTheme?
    /// 하단에 잠깐 떴다 사라지는 안내.
    @State private var toast: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            header
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 12) {
                    ForEach(ColorTheme.all) { card($0) }
                }
                .padding(.horizontal, 2).padding(.vertical, 2)
            }
            Text("테마를 구매하면 앱 전체 색이 바뀌어요. 보유한 테마는 언제든 바꿀 수 있어요.")
                .font(.system(size: 11))
                .foregroundColor(Theme.textTertiary)
        }
        .confirmationDialog("테마 구매", isPresented: Binding(
            get: { pending != nil },
            set: { if !$0 { pending = nil } }
        ), presenting: pending) { theme in
            Button("\(RankingStore.themeCost.formatted())코인에 구매") { buy(theme) }
            Button("취소", role: .cancel) {}
        } message: { theme in
            Text("‘\(theme.name)’ 테마를 \(RankingStore.themeCost.formatted())코인에 구매합니다.\n지금 \(store.coins.formatted())코인 보유 중이에요.")
        }
        .overlay(alignment: .bottom) {
            if let toast {
                Text(toast)
                    .font(.system(size: 13, weight: .bold))
                    .foregroundColor(.white)
                    .padding(.horizontal, 18).padding(.vertical, 10)
                    .background(Capsule().fill(Color.black.opacity(0.82)))
                    .padding(.bottom, 8)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(.spring(response: 0.35, dampingFraction: 0.8), value: toast)
    }

    /// 섹션 제목 + 현재 코인 잔액.
    private var header: some View {
        HStack {
            Text("색상 테마")
                .font(.system(size: 13, weight: .semibold))
                .foregroundColor(Theme.textSecondary)
            Spacer()
            HStack(spacing: 4) {
                GoldenMineIcon(size: 13)
                Text(store.coins.formatted())
                    .font(.system(size: 13, weight: .bold))
                    .foregroundColor(Theme.textSecondary)
                    .contentTransition(.numericText())
            }
        }
    }

    /// 테마 한 장(미리보기 + 이름 + 상태). 선택된 테마는 대표색 테두리로 강조한다.
    private func card(_ theme: ColorTheme) -> some View {
        let owned = store.ownsTheme(theme.id)
        let selected = appTheme.selectedID == theme.id
        return Button {
            tap(theme)
        } label: {
            VStack(spacing: 8) {
                preview(theme, owned: owned)
                Text(theme.name)
                    .font(.system(size: 13, weight: .bold))
                    .foregroundColor(Theme.text)
                status(theme, owned: owned, selected: selected)
            }
            .frame(width: 96)
            .padding(.vertical, 10)
            .background(
                RoundedRectangle(cornerRadius: 16)
                    .fill(Theme.fill)
                    .overlay(RoundedRectangle(cornerRadius: 16)
                        .stroke(selected ? theme.accent : Theme.border.opacity(0.4),
                                lineWidth: selected ? 2 : 1))
            )
        }
        .buttonStyle(.plain)
        .animation(.snappy, value: selected)
    }

    /// 테마 고유색으로 만든 미니 보드 미리보기. 미보유면 자물쇠를 덮는다.
    private func preview(_ theme: ColorTheme, owned: Bool) -> some View {
        ZStack {
            RoundedRectangle(cornerRadius: 12)
                .fill(theme.swatch(0.13))
                .overlay(alignment: .bottomTrailing) {
                    Circle().fill(theme.accent).frame(width: 12, height: 12).padding(6)
                }
            VStack(spacing: 4) {
                ForEach(0..<2, id: \.self) { _ in
                    HStack(spacing: 4) {
                        ForEach(0..<2, id: \.self) { _ in
                            RoundedRectangle(cornerRadius: 4)
                                .fill(theme.swatch(0.30))
                                .frame(width: 16, height: 16)
                        }
                    }
                }
            }
            if !owned {
                RoundedRectangle(cornerRadius: 12).fill(Color.black.opacity(0.30))
                Image(systemName: "lock.fill")
                    .font(.system(size: 18, weight: .bold))
                    .foregroundColor(.white.opacity(0.95))
            }
        }
        .frame(width: 72, height: 56)
    }

    /// 카드 하단 상태 — 사용 중 / 적용하기 / 가격(미보유).
    @ViewBuilder
    private func status(_ theme: ColorTheme, owned: Bool, selected: Bool) -> some View {
        if selected {
            HStack(spacing: 3) {
                Image(systemName: "checkmark.circle.fill")
                Text("사용 중")
            }
            .font(.system(size: 11, weight: .bold))
            .foregroundColor(theme.accent)
        } else if owned {
            Text("적용하기")
                .font(.system(size: 11, weight: .semibold))
                .foregroundColor(Theme.textSecondary)
        } else {
            HStack(spacing: 3) {
                GoldenMineIcon(size: 11)
                Text(RankingStore.themeCost.formatted())
            }
            .font(.system(size: 11, weight: .bold))
            .foregroundColor(Theme.text)
        }
    }

    /// 카드 탭 — 보유 중이면 바로 적용, 아니면 구매 확인 다이얼로그를 띄운다.
    private func tap(_ theme: ColorTheme) {
        Haptics.tap()
        if store.ownsTheme(theme.id) {
            appTheme.select(theme.id)
        } else {
            pending = theme
        }
    }

    /// 구매 확정 — 코인이 충분하면 구매하고 곧바로 적용한다. 모자라면 안내만.
    private func buy(_ theme: ColorTheme) {
        guard store.coins >= RankingStore.themeCost else {
            Haptics.notify(.error)
            showToast("코인이 부족해요 · 상점에서 충전할 수 있어요")
            return
        }
        if store.purchaseTheme(theme.id) {
            Haptics.notify(.success)
            appTheme.select(theme.id)
            showToast("‘\(theme.name)’ 테마를 적용했어요!")
        }
    }

    /// 하단 토스트를 잠깐 띄웠다 자동으로 내린다.
    private func showToast(_ msg: String) {
        toast = msg
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.8) {
            if toast == msg { toast = nil }
        }
    }
}

#Preview {
    RootView()
}
