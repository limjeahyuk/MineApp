import SwiftUI

/// 멀티 플레이 전용 페이지 — 홈에서 "멀티 플레이"를 누르면 풀스크린으로 열린다.
/// 위에서 게임(지뢰찾기·보물찾기·너에게 닿기를)을 고르고, 그 아래에서 설정과 대전 방식을 정한다.
/// 지뢰찾기는 종류·난이도를 한 카드로 묶어 압축하고, 대전 방식은 부제가 붙은 큰 리스트로 펼친다.
struct MultiplayerMenuView: View {
    let onLaunch: (GameLaunch) -> Void
    let onClose: () -> Void

    /// 어떤 게임으로 대전할지 — 상단 스위처에서 고른다.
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
        var practice: OnboardKind {
            switch self {
            case .mine:     return .mine
            case .treasure: return .treasure
            case .touch:    return .touch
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
    /// 코드로 참가 입력값 (세 게임 공용)
    @State private var code = ""
    /// 상점 시트 표시 여부(상단 코인 칩).
    @State private var showShop = false
    /// ? 버튼으로 연 연습 보드(게임별).
    @State private var practice: OnboardKind?

    private var normalizedCode: String { RoomCode.normalize(code) }

    /// 코인 잔액을 상단 칩에 실시간으로 보여주려고 관찰한다.
    @ObservedObject private var store = RankingStore.shared

    private let ruleAccent = Color(red: 0.92, green: 0.32, blue: 0.55)        // 종류 = 핑크
    private let difficultyAccent = Color(red: 0.96, green: 0.74, blue: 0.18)  // 난이도 = 노랑
    private let difficultyText = Color(red: 0.20, green: 0.13, blue: 0.0)     // 노랑 위 글씨(어두운 색)
    private let friendAccent = Color(red: 0.55, green: 0.35, blue: 0.85)      // 방/코드 = 보라
    private let raceColor = Color(red: 0.20, green: 0.55, blue: 0.95)         // 레이스/온라인 = 파랑
    private let botColor = Color(red: 0.20, green: 0.62, blue: 0.50)          // 봇/랜덤 = 초록
    private let gold = Color(red: 0.95, green: 0.78, blue: 0.30)
    private let contentMaxWidth: CGFloat = 460

    /// 베이스 색을 살짝 밝은→진한으로 흐르는 그라데이션으로 — 버튼에 입체감을 준다.
    private func grad(_ c: Color) -> LinearGradient {
        LinearGradient(colors: [c, c.opacity(0.80)],
                       startPoint: .topLeading, endPoint: .bottomTrailing)
    }

    var body: some View {
        ZStack {
            Theme.bg.ignoresSafeArea()
            VStack(spacing: 0) {
                navBar
                ScrollView(showsIndicators: false) {
                    VStack(spacing: 22) {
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
                    .frame(maxWidth: contentMaxWidth)
                    .frame(maxWidth: .infinity)
                    .padding(.horizontal, 20)
                    .padding(.top, 18)
                    .padding(.bottom, 30)
                    .animation(.easeInOut(duration: 0.22), value: game)
                }
            }
        }
        .sheet(isPresented: $showShop) {
            ShopView(initialTab: .coins, onClose: { showShop = false })
        }
        .fullScreenCover(item: $practice) { kind in
            PracticeView(script: kind.script, finishTitle: "닫기") { practice = nil }
        }
    }

    // MARK: 상단 바 — 뒤로 / 제목 / 코인

    private var navBar: some View {
        HStack {
            Button {
                Haptics.tap()
                onClose()
            } label: {
                Image(systemName: "chevron.left")
                    .font(.system(size: 16, weight: .bold))
                    .foregroundColor(Theme.textSecondary)
                    .frame(width: 36, height: 36)
                    .background(Circle().fill(Theme.fill))
            }
            .buttonStyle(.plain)

            Spacer()

            Button {
                Haptics.tap()
                showShop = true
            } label: {
                HStack(spacing: 6) {
                    GoldenMineIcon(size: 16)
                    Text(store.coins.formatted())
                        .font(.system(size: 14, weight: .bold, design: .rounded))
                        .foregroundColor(Theme.text)
                        .contentTransition(.numericText())
                        .animation(.snappy, value: store.coins)
                    Image(systemName: "plus.circle.fill")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundColor(gold)
                }
                .padding(.leading, 12).padding(.trailing, 9).padding(.vertical, 7)
                .background(Capsule().fill(Theme.fill)
                    .overlay(Capsule().stroke(gold.opacity(0.4), lineWidth: 1)))
            }
            .buttonStyle(.plain)
        }
        .overlay(
            Text("멀티 플레이")
                .font(.system(size: 17, weight: .bold))
                .foregroundColor(Theme.text)
        )
        .padding(.horizontal, 16)
        .padding(.top, 8)
        .padding(.bottom, 10)
    }

    // MARK: 게임 스위처 — 지뢰찾기 / 보물찾기 / 너에게 닿기를

    private var gameSwitcher: some View {
        HStack(spacing: 6) {
            ForEach(Game.allCases) { g in
                gameTab(g)
                    .overlay(alignment: .topTrailing) {
                        PracticeHelpButton { practice = g.practice }
                    }
            }
        }
        .padding(5)
        .background(RoundedRectangle(cornerRadius: 16).fill(Theme.fill))
    }

    private func gameTab(_ g: Game) -> some View {
        let selected = g == game
        return Button {
            Haptics.tap()
            game = g
        } label: {
            VStack(spacing: 5) {
                Text(g.emoji).font(.system(size: 22))
                Text(g.title)
                    .font(.system(size: 12.5, weight: .bold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
            .foregroundColor(selected ? .white : Theme.textSecondary)
            .frame(maxWidth: .infinity)
            .frame(height: 62)
            .background(
                RoundedRectangle(cornerRadius: 12)
                    .fill(selected ? AnyShapeStyle(grad(g.accent)) : AnyShapeStyle(Color.clear))
                    .shadow(color: selected ? g.accent.opacity(0.35) : .clear, radius: 8, y: 4)
            )
        }
        .buttonStyle(.plain)
    }

    // MARK: 지뢰찾기 — 종류·난이도(한 카드) + 대전 방식(리스트)

    private var mineSection: some View {
        VStack(alignment: .leading, spacing: 18) {
            setupCard
            VStack(alignment: .leading, spacing: 10) {
                sectionLabel("대전 방식", accent: Game.mine.accent)
                actionRow(icon: "bolt.fill", title: "랜덤 매칭",
                          subtitle: "실시간으로 상대를 찾아 대전", color: raceColor) {
                    onLaunch(.quickRace(difficulty, rule))
                }
                actionRow(icon: "cpu", title: "봇과 대전",
                          subtitle: "오프라인에서 연습", color: botColor) {
                    onLaunch(.bot(difficulty, rule))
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

    /// 종류 + 난이도를 한 카드에 압축해서 보여준다(밀도를 낮춘 설정 묶음).
    private var setupCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 9) {
                sectionLabel("종류", accent: ruleAccent)
                rulePicker
            }
            VStack(alignment: .leading, spacing: 9) {
                HStack(spacing: 7) {
                    Circle().fill(difficultyAccent).frame(width: 7, height: 7)
                    Text("난이도")
                        .font(.system(size: 13, weight: .bold))
                        .foregroundColor(Theme.textSecondary)
                    if rule == .coop {
                        Text("· 합동은 고급·최고급만")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundColor(Theme.textTertiary)
                    }
                    Spacer()
                }
                difficultyPicker
            }
        }
        .padding(14)
        .background(
            RoundedRectangle(cornerRadius: 16)
                .fill(Theme.surface)
                .overlay(RoundedRectangle(cornerRadius: 16)
                    .stroke(Theme.border.opacity(0.5), lineWidth: 1))
        )
    }

    /// 승리 규칙 선택 (스피드 / 지뢰 대결 / 합동) — 제목만 둔 압축 칩.
    private var rulePicker: some View {
        HStack(spacing: 8) {
            ForEach(RaceRule.allCases, id: \.rawValue) { r in
                Button {
                    Haptics.tap()
                    withAnimation(.easeInOut(duration: 0.2)) {
                        rule = r
                        // 합동으로 바꾸면 허용되지 않는 난이도는 고급으로 보정한다.
                        if !r.allowedDifficulties.contains(difficulty) {
                            difficulty = r.allowedDifficulties.first ?? .expert
                        }
                    }
                } label: {
                    Text(r.title)
                        .font(.system(size: 14, weight: .bold))
                        .foregroundColor(rule == r ? .white : Theme.textSecondary)
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .background(RoundedRectangle(cornerRadius: 11)
                            .fill(rule == r ? AnyShapeStyle(grad(ruleAccent)) : AnyShapeStyle(Theme.fill)))
                }
                .buttonStyle(.plain)
            }
        }
    }

    /// 난이도 선택 — 현재 규칙이 허용하는 난이도만 보여준다(합동은 고급·최고급).
    private var difficultyPicker: some View {
        HStack(spacing: 8) {
            ForEach(rule.allowedDifficulties) { d in
                Button {
                    Haptics.tap()
                    difficulty = d
                } label: {
                    Text(d.rawValue)
                        .font(.system(size: 14, weight: .bold))
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                        .foregroundColor(difficulty == d ? difficultyText : Theme.textSecondary)
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .background(RoundedRectangle(cornerRadius: 11)
                            .fill(difficulty == d ? AnyShapeStyle(grad(difficultyAccent)) : AnyShapeStyle(Theme.fill)))
                }
                .buttonStyle(.plain)
            }
        }
    }

    // MARK: 보물찾기 — 온라인 대전 · 혼자 연습

    private var treasureSection: some View {
        VStack(alignment: .leading, spacing: 18) {
            blurb(emoji: "💎",
                  text: "지뢰밭을 헤치고 같은 보드의 가운데 보물까지 먼저 도달하면 승리해요.")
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

    // MARK: 너에게 닿기를 — 협동(랜덤·방 만들기·코드 참가)

    private var touchSection: some View {
        VStack(alignment: .leading, spacing: 18) {
            blurb(emoji: "🤝",
                  text: "80×80 보드 양 끝에서 시작해, 안개를 헤치고 길을 뚫어 서로 만나면 둘 다 성공! 걸린 시간이 협동 랭킹에 올라가요.")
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

    // MARK: 공용 컴포넌트

    /// 게임 규칙을 한 줄로 안내하는 작은 카드.
    private func blurb(emoji: String, text: String) -> some View {
        HStack(spacing: 11) {
            Text(emoji).font(.system(size: 22))
            Text(text)
                .font(.system(size: 12, weight: .medium))
                .foregroundColor(Theme.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .padding(14)
        .background(RoundedRectangle(cornerRadius: 14).fill(Theme.fill))
    }

    private func sectionLabel(_ text: String, accent: Color) -> some View {
        HStack(spacing: 7) {
            Circle().fill(accent).frame(width: 7, height: 7)
            Text(text)
                .font(.system(size: 13, weight: .bold))
                .foregroundColor(Theme.textSecondary)
            Spacer()
        }
    }

    /// 가로로 긴 액션 행 (랜덤 매칭 · 방 만들기 · 혼자 연습 등).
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

    /// 코드 입력 + 참가 버튼 (세 게임 공용 — 누른 게임에 맞춰 action을 넘긴다).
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
}

#Preview {
    MultiplayerMenuView(onLaunch: { _ in }, onClose: {})
}
