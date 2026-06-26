import SwiftUI

// MARK: - 튜토리얼 데이터 모델

/// 미니보드 한 칸의 종류 (튜토리얼 일러스트 전용 — 실제 게임 셀과 별개).
enum TutoCell: Equatable {
    case hidden            // 닫힌 칸(아직 모름)
    case empty             // 열린 빈 칸(주변 지뢰 0)
    case number(Int)       // 열린 숫자 칸
    case flag              // 깃발(지뢰로 확정 표시)
    case mine              // 결론: 여기는 지뢰 (빨강 강조)
    case safe              // 결론: 여기는 안전 (초록 강조)
    case wall              // 보드 밖(벽) — 빈 공간
}

/// 튜토리얼 한 과 — 제목·설명·미니보드·결론.
struct TutoLesson: Identifiable {
    let id = UUID()
    let badge: String       // 좌상단 배지(숫자/이모지)
    let title: String
    let detail: String      // 상황 설명
    let board: [[TutoCell]] // 미니보드
    let conclusion: String  // 핵심 결론(한 줄)
}

// MARK: - 튜토리얼 콘텐츠

enum TutorialContent {
    /// 자주 쓰는 지뢰찾기 공식 모음.
    static let lessons: [TutoLesson] = [
        // 1. 기본 규칙
        TutoLesson(
            badge: "①",
            title: "숫자의 의미",
            detail: "열린 숫자는 그 칸과 맞닿은 8칸 안에 있는 지뢰의 개수예요. "
                  + "아래 '2'는 주변 닫힌 칸 중 정확히 2개가 지뢰라는 뜻이에요.",
            board: [
                [.hidden, .hidden, .hidden],
                [.hidden, .number(2), .hidden],
                [.empty,  .empty,    .empty],
            ],
            conclusion: "숫자 = 인접한 8칸 속 지뢰 수"
        ),

        // 2. 숫자 = 닫힌 칸 수 → 모두 지뢰
        TutoLesson(
            badge: "②",
            title: "전부 지뢰일 때",
            detail: "숫자와 맞닿은 '닫힌 칸 수'가 그 숫자와 같다면, 그 닫힌 칸은 모두 지뢰예요. "
                  + "여기 '3'에 닫힌 칸이 딱 3개뿐이라, 셋 다 지뢰로 확정돼요.",
            board: [
                [.mine,  .mine,     .mine],
                [.empty, .number(3), .empty],
                [.empty, .empty,    .empty],
            ],
            conclusion: "닫힌 칸 수 = 숫자 → 전부 지뢰(깃발)"
        ),

        // 3. 숫자 = 깃발 수 → 나머지 안전 (chord)
        TutoLesson(
            badge: "③",
            title: "전부 안전할 때",
            detail: "이미 꽂은 깃발 수가 숫자와 같다면, 그 숫자 주변의 남은 닫힌 칸은 모두 안전해요. "
                  + "'1' 옆 깃발이 1개라 나머지 칸은 안심하고 열 수 있어요.",
            board: [
                [.flag,  .safe,     .safe],
                [.empty, .number(1), .safe],
                [.empty, .empty,    .safe],
            ],
            conclusion: "깃발 수 = 숫자 → 나머지는 모두 안전"
        ),

        // 4. 1-2-1 패턴
        TutoLesson(
            badge: "1·2·1",
            title: "1-2-1 패턴",
            detail: "한 줄로 1-2-1이 나오고 한쪽이 트여 있으면, 양쪽 1 끝의 칸이 지뢰, "
                  + "가운데 2 위의 칸은 안전이에요. 가장 자주 나오는 공식이에요.",
            board: [
                [.mine,      .safe,      .mine],
                [.number(1), .number(2), .number(1)],
                [.empty,     .empty,     .empty],
            ],
            conclusion: "양 끝(1) = 지뢰, 가운데(2) = 안전"
        ),

        // 5. 1-2-2-1 패턴
        TutoLesson(
            badge: "1·2·2·1",
            title: "1-2-2-1 패턴",
            detail: "1-2-2-1이 한 줄로 늘어서면 가운데 두 칸(2 위)이 지뢰, "
                  + "양 끝(1 위)이 안전이에요. 1-2-1과 짝꿍처럼 외워두면 좋아요.",
            board: [
                [.safe,      .mine,      .mine,      .safe],
                [.number(1), .number(2), .number(2), .number(1)],
                [.empty,     .empty,     .empty,     .empty],
            ],
            conclusion: "가운데 둘(2·2) = 지뢰, 양 끝(1·1) = 안전"
        ),

        // 6. 1-1 부분집합 패턴
        TutoLesson(
            badge: "1·1",
            title: "1-1 패턴",
            detail: "벽을 따라 1-1이 이어질 때, 왼쪽 1이 보는 칸이 오른쪽 1이 보는 칸에 포함되면 "
                  + "그 바깥쪽 칸은 안전해요. 지뢰 위치는 아직 몰라도 안전칸부터 열 수 있어요.",
            board: [
                [.hidden,    .hidden,    .safe],
                [.number(1), .number(1), .empty],
                [.wall,      .wall,      .empty],
            ],
            conclusion: "겹치는 칸 바깥(▢)은 안전 — 먼저 열기"
        ),
    ]
}

// MARK: - 기초 가이드 데이터 (처음 하는 사람용)

/// 가이드 한 줄에 쓰는 아이콘 — 이모지 또는 SF Symbol(색 지정).
enum GuideIcon {
    case emoji(String)
    case symbol(String, Color)
}

/// 기초 가이드 한 줄 — 아이콘 + 제목 + 설명.
struct GuideItem: Identifiable {
    let id = UUID()
    let icon: GuideIcon
    let title: String
    let detail: String
}

enum GuideContent {
    private static let flagRed  = Color(red: 0.90, green: 0.30, blue: 0.24)
    private static let zoomBlue = Color(red: 0.20, green: 0.45, blue: 0.85)
    private static let itemPurple = Color(red: 0.58, green: 0.42, blue: 0.96)

    /// 기본 조작 — 탭·길게 누르기·숫자의 뜻·일괄 열기.
    static let controls: [GuideItem] = [
        GuideItem(
            icon: .emoji("👆"),
            title: "칸 열기 — 탭",
            detail: "닫힌 칸을 가볍게 탭하면 열려요. 첫 탭은 그 칸과 둘레까지 절대 지뢰가 아니니, 안심하고 아무 데나 시작하세요."),
        GuideItem(
            icon: .emoji("🚩"),
            title: "깃발 꽂기 — 길게 누르기",
            detail: "지뢰라고 생각되는 칸을 길게 누르면 깃발이 꽂혀요. 실수로 열지 않게 표시해 두는 용도이고, 다시 길게 누르면 빠져요."),
        GuideItem(
            icon: .emoji("🔢"),
            title: "숫자의 뜻",
            detail: "열린 숫자는 그 칸과 맞닿은 8칸 안에 숨은 지뢰의 개수예요. '3'이면 둘레에 지뢰가 정확히 3개라는 뜻이에요."),
        GuideItem(
            icon: .symbol("hand.tap.fill", itemPurple),
            title: "숫자 탭 = 주변 한꺼번에 열기",
            detail: "숫자 둘레에 그 숫자만큼 깃발을 다 꽂았다면, 그 숫자를 한 번 더 탭해 남은 칸을 한꺼번에 열 수 있어요. 빠르게 푸는 핵심이에요. 단, 깃발이 틀렸으면 지뢰가 열려 지니 깃발이 확실할 때만 쓰세요."),
    ]

    /// 화면 버튼·표시 — 얼굴/깃발모드/확대/카운터/아이템/메뉴.
    static let buttons: [GuideItem] = [
        GuideItem(
            icon: .emoji("🙂"),
            title: "얼굴 버튼 — 다시 시작",
            detail: "가운데 표정을 누르면 같은 판을 처음부터 다시 시작해요. 진행 중엔 🙂, 이기면 😎, 지면 😵 로 표정이 바뀌어요."),
        GuideItem(
            icon: .symbol("flag.fill", flagRed),
            title: "깃발 모드 버튼",
            detail: "켜면 탭만으로 깃발을 꽂아요(탭=깃발, 길게=칸 열기로 반대가 돼요). 깃발을 많이 꽂을 때 편해요."),
        GuideItem(
            icon: .symbol("plus.magnifyingglass", zoomBlue),
            title: "확대 버튼",
            detail: "보드를 크게 키워서 보고 드래그로 움직일 수 있어요. 칸이 작은 고급·최고급에서 특히 유용해요."),
        GuideItem(
            icon: .emoji("💣"),
            title: "왼쪽 숫자판 — 남은 지뢰",
            detail: "전체 지뢰 수에서 꽂은 깃발 수를 뺀 값이에요. 깃발을 꽂을수록 줄어들어, 0이 되면 깃발을 다 꽂은 거예요."),
        GuideItem(
            icon: .emoji("⏱️"),
            title: "오른쪽 숫자판 — 시간",
            detail: "시작부터 흐른 시간(초)이에요. 최고 기록과 랭킹은 이 시간으로 매겨져요."),
        GuideItem(
            icon: .symbol("wand.and.rays", itemPurple),
            title: "자동깃발 아이템",
            detail: "확실한 지뢰 칸에 깃발을 자동으로 꽂아주는 도우미예요. 아이템을 켜고 숫자칸을 고르면 그 둘레 지뢰에 깃발이 꽂혀요. (초급·중급은 우측 하단, 고급·최고급은 우측 가장자리 손잡이)"),
        GuideItem(
            icon: .symbol("ellipsis", Color(white: 0.6)),
            title: "⋯ 메뉴 — 판 코드",
            detail: "지금 판의 코드를 복사·공유할 수 있어요. 친구가 같은 코드를 입력하면 똑같은 판으로 대결할 수 있어요."),
    ]
}

// MARK: - 멀티 플레이 가이드 데이터

enum MultiGuideContent {
    private static let mineBlue     = Color(red: 0.25, green: 0.55, blue: 0.95)
    private static let treasureGold = Color(red: 0.95, green: 0.74, blue: 0.24)
    private static let touchGreen   = Color(red: 0.40, green: 0.70, blue: 0.55)

    /// 멀티 한 종류 — 게임 소개 + 승리 조건 + 규칙/특수 규칙 목록.
    struct Game: Identifiable {
        let id = UUID()
        let emoji: String
        let title: String
        let tagline: String
        let accent: Color
        let goal: String           // 승리 조건 한 줄
        let rules: [GuideItem]     // 규칙·특수 규칙
    }

    /// 모든 멀티 공통 — 시작(매칭) 방법.
    static let startMethods: [GuideItem] = [
        GuideItem(
            icon: .emoji("🎲"),
            title: "랜덤 매칭",
            detail: "비슷한 때 접속한 다른 사람과 자동으로 짝지어 같은 보드에서 시작해요. 혼자 눌러도 상대를 찾아줘요."),
        GuideItem(
            icon: .emoji("🔑"),
            title: "방 만들기 · 코드로 참가",
            detail: "방을 만들면 6자리 코드가 나와요. 친구가 그 코드를 입력하면 둘이 같은 방, 똑같은 보드에서 대결해요. (지뢰찾기는 방을 만든 사람이 종류·난이도를 정해요.)"),
        GuideItem(
            icon: .emoji("🤖"),
            title: "봇과 대전 · 혼자 연습",
            detail: "인터넷 없이도 연습할 수 있어요. 지뢰찾기는 봇과 대전, 보물찾기는 혼자 연습으로 들어가요."),
    ]

    static let games: [Game] = [
        // 💣 지뢰찾기 — 스피드 / 지뢰 대결 / 합동
        Game(
            emoji: "💣",
            title: "지뢰찾기",
            tagline: "같은 보드, 세 가지 승부",
            accent: mineBlue,
            goal: "같은 지뢰판을 두 사람이 함께 풀어요. 고른 종류에 따라 이기는 방법이 달라져요.",
            rules: [
                GuideItem(icon: .emoji("🏃"), title: "스피드",
                    detail: "같은 보드를 각자 풀어, 안전한 칸을 먼저 다 연 사람이 승리해요. 상대 진행도가 화면 위에 막대로 보여요."),
                GuideItem(icon: .emoji("⚔️"), title: "지뢰 대결",
                    detail: "한 보드를 실시간으로 함께 봐요. 보드가 끝났을 때 깃발로 지뢰를 더 많이 맞힌 사람이 승리예요(맞힌 깃발 +1, 틀린 깃발 −1). 밟아 터진 지뢰는 누구의 점수도 아니에요."),
                GuideItem(icon: .emoji("🤝"), title: "합동",
                    detail: "한 보드를 둘이 함께 풀어 안전한 칸을 모두 열면 같이 승리해요. 단, 둘 중 누구든 지뢰를 밟으면 함께 패배하니 호흡이 중요해요."),
                GuideItem(icon: .symbol("slider.horizontal.3", mineBlue), title: "난이도·상대 고르기",
                    detail: "초급부터 최고급까지 난이도를 고르고, 실시간 매칭·봇·친구 방 중에서 상대를 정할 수 있어요."),
            ]),

        // 💎 보물찾기 — 가운데 보물까지 먼저
        Game(
            emoji: "💎",
            title: "보물찾기",
            tagline: "가운데 보물까지 먼저!",
            accent: treasureGold,
            goal: "같은 보드에서 각자 구석에서 출발해, 가운데 보물 칸을 먼저 연 사람이 승리해요.",
            rules: [
                GuideItem(icon: .emoji("🧭"), title: "반대편 구석에서 출발",
                    detail: "방을 만든 사람은 왼쪽 위, 참가한 사람은 오른쪽 아래에서 시작해요. 둘 다 가운데를 향해 길을 뚫어요."),
                GuideItem(icon: .emoji("🧱"), title: "길 이어 파기",
                    detail: "이미 연 칸 근처만 열 수 있어요. 출발 구석에서 중앙까지 한 칸씩 길을 이어 나가야 해요."),
                GuideItem(icon: .emoji("💥"), title: "지뢰는 함정 (안 죽어요)",
                    detail: "밟아도 게임오버는 아니에요. 대신 주변 5×5 칸이 도로 닫히고 잠깐 멈춰요(그 안 지뢰도 다시 섞여요). 그만큼 시간을 잃죠."),
                GuideItem(icon: .emoji("🌶️"), title: "중앙일수록 빽빽",
                    detail: "가운데로 갈수록 지뢰가 촘촘해져요. 보물 코앞이 가장 어려운 구간이에요."),
                GuideItem(icon: .symbol("person.fill", treasureGold), title: "혼자 연습",
                    detail: "상대 없이 같은 규칙으로 길 뚫기를 연습할 수 있어요."),
            ]),

        // 🤝 너에게 닿기를 — 협동, 서로 만나기
        Game(
            emoji: "🤝",
            title: "너에게 닿기를",
            tagline: "길 뚫어 서로 만나기 · 협동",
            accent: touchGreen,
            goal: "80×80 큰 보드 양 끝에서 시작한 두 사람이 서로를 향해 길을 파, 두 사람이 연 칸이 맞닿으면 둘 다 성공! 만나기까지 걸린 시간이 협동 랭킹에 올라가요.",
            rules: [
                GuideItem(icon: .emoji("🌫️"), title: "안개 — 내 주변만 보여요",
                    detail: "내가 연 칸 둘레 3칸까지만 보여요. 상대가 가까이 오면 상대 칸·깃발이 내 안개 안에 나타나 '근처에 왔다'를 알 수 있어요."),
                GuideItem(icon: .emoji("🧱"), title: "길 이어 파기",
                    detail: "지뢰찾기처럼 이미 연 칸 옆만 열 수 있어요. 상대가 있을 방향으로 한 줄씩 길을 이어가세요."),
                GuideItem(icon: .emoji("💣"), title: "지뢰 밟으면 둘 다 손해",
                    detail: "1.5초 동안 멈추고, 게다가 파트너가 꽂아둔 깃발 1개가 무작위로 빠져요. 협동이라 내 실수가 파트너에게도 영향을 줘요."),
                GuideItem(icon: .emoji("📣"), title: "확성기 5개",
                    detail: "보드에 숨은 확성기 칸을 열면 파트너 화면에 '여기서 울렸어요' 방향 화살표가 잠깐 떠요. 만날 방향을 잡는 데 도움이 돼요."),
                GuideItem(icon: .symbol("flag.fill", touchGreen), title: "깃발은 서로의 신호",
                    detail: "꽂은 깃발은 파트너 안개에도 보여서 '여기 지뢰 있어'라고 알려주는 신호가 돼요."),
            ]),
    ]
}

// MARK: - 미니보드 렌더러

/// 튜토리얼 일러스트용 정적 미니보드.
private struct TutoBoardView: View {
    let board: [[TutoCell]]
    var cell: CGFloat = 38
    private let spacing: CGFloat = 4

    var body: some View {
        VStack(spacing: spacing) {
            ForEach(Array(board.enumerated()), id: \.offset) { _, row in
                HStack(spacing: spacing) {
                    ForEach(Array(row.enumerated()), id: \.offset) { _, c in
                        TutoCellView(cell: c, size: cell)
                    }
                }
            }
        }
    }
}

private struct TutoCellView: View {
    let cell: TutoCell
    let size: CGFloat

    private let mineRed = Color(red: 0.92, green: 0.34, blue: 0.34)
    private let safeGreen = Color(red: 0.30, green: 0.78, blue: 0.48)

    var body: some View {
        ZStack {
            background
            content
        }
        .frame(width: size, height: size)
    }

    @ViewBuilder
    private var background: some View {
        switch cell {
        case .wall:
            Color.clear
        case .empty, .number:
            RoundedRectangle(cornerRadius: 3)
                .fill(Theme.cellRevealed)
                .overlay(RoundedRectangle(cornerRadius: 3).stroke(Theme.cellRevealedStroke, lineWidth: 0.5))
        case .mine:
            RoundedRectangle(cornerRadius: 4)
                .fill(mineRed.opacity(0.22))
                .overlay(RoundedRectangle(cornerRadius: 4).stroke(mineRed, lineWidth: 1.5))
        case .safe:
            RoundedRectangle(cornerRadius: 4)
                .fill(safeGreen.opacity(0.22))
                .overlay(RoundedRectangle(cornerRadius: 4).stroke(safeGreen, lineWidth: 1.5))
        case .hidden, .flag:
            RoundedRectangle(cornerRadius: 3)
                .fill(LinearGradient(colors: [Theme.cellClosedTop, Theme.cellClosedBottom],
                                     startPoint: .topLeading, endPoint: .bottomTrailing))
                .overlay(RoundedRectangle(cornerRadius: 3).stroke(Theme.cellClosedStroke, lineWidth: 0.5))
        }
    }

    @ViewBuilder
    private var content: some View {
        switch cell {
        case .number(let n):
            Text("\(n)")
                .font(.system(size: size * 0.55, weight: .heavy, design: .rounded))
                .foregroundColor(numberColor(n))
        case .flag:
            Text("🚩").font(.system(size: size * 0.46))
        case .mine:
            Text("💣").font(.system(size: size * 0.46))
        case .safe:
            Image(systemName: "checkmark")
                .font(.system(size: size * 0.4, weight: .black))
                .foregroundColor(safeGreen)
        case .empty, .hidden, .wall:
            EmptyView()
        }
    }

    /// CellView의 숫자 색과 동일하게 맞춤(라이트/다크 적응형).
    private func numberColor(_ n: Int) -> Color {
        switch n {
        case 1: return Theme.rgb(dark: (0.40, 0.70, 1.00), light: (0.10, 0.20, 0.85))
        case 2: return Theme.rgb(dark: (0.40, 0.85, 0.45), light: (0.10, 0.50, 0.12))
        case 3: return Theme.rgb(dark: (1.00, 0.45, 0.45), light: (0.80, 0.05, 0.05))
        case 4: return Theme.rgb(dark: (0.70, 0.58, 1.00), light: (0.30, 0.10, 0.55))
        case 5: return Theme.rgb(dark: (1.00, 0.72, 0.32), light: (0.55, 0.20, 0.05))
        case 6: return Theme.rgb(dark: (0.35, 0.85, 0.85), light: (0.05, 0.45, 0.50))
        case 7: return Theme.text
        default: return Theme.textSecondary
        }
    }
}

// MARK: - 튜토리얼 화면

/// 가이드 화면 — 상단 탭으로 [튜토리얼](기초 조작) / [공략](공식 패턴)을 나눠 본다.
struct TutorialView: View {
    let onClose: () -> Void

    /// 상단 탭 — 튜토리얼(기초) / 공략(패턴) / 멀티(대전 모드)
    enum Tab: String, CaseIterable, Identifiable {
        case basics = "튜토리얼"
        case patterns = "공략"
        case multi = "멀티"
        var id: String { rawValue }
    }
    @State private var tab: Tab = .basics

    private let sheetBackground = Theme.surface
    private let accent = Color(red: 0.25, green: 0.55, blue: 0.95)
    private let mineRed = Color(red: 0.92, green: 0.34, blue: 0.34)
    private let safeGreen = Color(red: 0.30, green: 0.78, blue: 0.48)

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                tabBar
                // 좌우로 슬라이드해서 탭을 넘길 수 있다(상단 탭 버튼과 동기화).
                TabView(selection: $tab) {
                    tabPage { basicsTab }.tag(Tab.basics)
                    tabPage { patternsTab }.tag(Tab.patterns)
                    tabPage { multiTab }.tag(Tab.multi)
                }
                .tabViewStyle(.page(indexDisplayMode: .never))
            }
            .frame(maxWidth: .infinity)
            .background(sheetBackground.ignoresSafeArea())
            .navigationTitle("가이드")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("닫기") { onClose() }
                }
            }
        }
    }

    // MARK: 상단 탭 바

    private var tabBar: some View {
        HStack(spacing: 8) {
            ForEach(Tab.allCases) { t in
                Button {
                    Haptics.tap()
                    withAnimation(.easeInOut(duration: 0.15)) { tab = t }
                } label: {
                    Text(t.rawValue)
                        .font(.system(size: 15, weight: .bold))
                        .foregroundColor(tab == t ? .white : Theme.textSecondary)
                        .frame(maxWidth: .infinity)
                        .frame(height: 42)
                        .background(RoundedRectangle(cornerRadius: 11)
                            .fill(tab == t ? accent : Theme.fill))
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 18)
        .padding(.top, 12)
        .padding(.bottom, 8)
    }

    /// 한 탭 페이지 — 스와이프로 넘길 수 있게 각 탭 콘텐츠를 독립 스크롤뷰로 감싼다.
    @ViewBuilder
    private func tabPage<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        ScrollView(showsIndicators: false) {
            content()
                .padding(.horizontal, 18)
                .padding(.top, 8)
                .padding(.bottom, 28)
        }
    }

    // MARK: 튜토리얼 탭 — 게임 목표 · 기본 조작 · 화면 버튼

    private var basicsTab: some View {
        VStack(spacing: 14) {
            objectiveCard
            sectionHeader("🕹️ 기본 조작")
            ForEach(GuideContent.controls) { guideRow($0) }
            sectionHeader("🔘 화면 버튼·표시")
            ForEach(GuideContent.buttons) { guideRow($0) }
        }
    }

    // MARK: 공략 탭 — 자주 나오는 공식(패턴)

    private var patternsTab: some View {
        VStack(spacing: 14) {
            patternsIntro
            legend
            ForEach(TutorialContent.lessons) { lesson in
                lessonCard(lesson)
            }
        }
    }

    private var patternsIntro: some View {
        VStack(spacing: 6) {
            Text("🧠 지뢰찾기 공식")
                .font(.system(size: 17, weight: .heavy, design: .rounded))
                .foregroundColor(.white)
            Text("자주 나오는 패턴을 익히면 찍지 않고도 풀 수 있어요.")
                .font(.system(size: 13))
                .foregroundColor(Theme.textSecondary)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 4)
        .padding(.bottom, 2)
    }

    // MARK: 멀티 탭 — 대전·협동 모드 안내

    private var multiTab: some View {
        VStack(spacing: 14) {
            multiIntro
            sectionHeader("🚀 시작 방법")
            ForEach(MultiGuideContent.startMethods) { guideRow($0) }
            sectionHeader("🎮 게임별 규칙")
            ForEach(MultiGuideContent.games) { multiGameCard($0) }
        }
    }

    private var multiIntro: some View {
        VStack(spacing: 6) {
            Text("🏁 멀티 플레이")
                .font(.system(size: 17, weight: .heavy, design: .rounded))
                .foregroundColor(.white)
            Text("세 가지 게임을 친구나 랜덤 상대와 함께 즐겨요. 같은 방에 들어가면 똑같은 보드에서 겨뤄요.")
                .font(.system(size: 13))
                .foregroundColor(Theme.textSecondary)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 4)
        .padding(.bottom, 2)
    }

    /// 멀티 게임 한 종류 카드 — 헤더(이모지+제목) + 승리 조건 + 규칙 목록.
    private func multiGameCard(_ game: MultiGuideContent.Game) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 12) {
                Text(game.emoji)
                    .font(.system(size: 26))
                    .frame(width: 50, height: 50)
                    .background(Circle().fill(game.accent.opacity(0.18)))
                VStack(alignment: .leading, spacing: 2) {
                    Text(game.title)
                        .font(.system(size: 18, weight: .heavy, design: .rounded))
                        .foregroundColor(Theme.text)
                    Text(game.tagline)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundColor(game.accent)
                }
                Spacer(minLength: 0)
            }

            // 승리 조건 강조 줄
            HStack(alignment: .top, spacing: 8) {
                Image(systemName: "trophy.fill")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundColor(game.accent)
                    .padding(.top, 1)
                Text(game.goal)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(Theme.text)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.horizontal, 12).padding(.vertical, 10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 10).fill(game.accent.opacity(0.12)))

            VStack(spacing: 8) {
                ForEach(game.rules) { multiRuleRow($0) }
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity)
        .background(RoundedRectangle(cornerRadius: 16).fill(Theme.fill))
    }

    /// 멀티 카드 안에 들어가는 규칙 한 줄 — guideRow와 같은 모양이지만 카드 위라 한 단계 어두운 배경.
    private func multiRuleRow(_ item: GuideItem) -> some View {
        HStack(alignment: .top, spacing: 11) {
            guideBadge(item.icon)
            VStack(alignment: .leading, spacing: 3) {
                Text(item.title)
                    .font(.system(size: 14, weight: .bold))
                    .foregroundColor(Theme.text)
                Text(item.detail)
                    .font(.system(size: 13))
                    .foregroundColor(Theme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .padding(11)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 11).fill(Theme.bg))
    }

    /// 게임 목표 — 가이드 맨 위 강조 카드.
    private var objectiveCard: some View {
        HStack(alignment: .top, spacing: 12) {
            Text("🎯").font(.system(size: 26))
            VStack(alignment: .leading, spacing: 4) {
                Text("게임 목표")
                    .font(.system(size: 16, weight: .bold))
                    .foregroundColor(.white)
                Text("지뢰가 숨은 칸을 피해, 지뢰가 없는 칸을 모두 열면 승리예요. 지뢰를 열면 그 판은 끝나요. 숫자를 단서로 지뢰 위치를 추리하는 게 핵심이에요.")
                    .font(.system(size: 13))
                    .foregroundColor(Theme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 16)
                .fill(Theme.fill)
                .overlay(RoundedRectangle(cornerRadius: 16)
                    .stroke(Color(red: 0.95, green: 0.78, blue: 0.30).opacity(0.5), lineWidth: 1))
        )
    }

    /// 섹션 구분 헤더.
    private func sectionHeader(_ text: String) -> some View {
        HStack {
            Text(text)
                .font(.system(size: 15, weight: .heavy, design: .rounded))
                .foregroundColor(Theme.text)
            Spacer()
        }
        .padding(.top, 4)
    }

    /// 기초 가이드 한 줄 카드 — 아이콘 배지 + 제목 + 설명.
    private func guideRow(_ item: GuideItem) -> some View {
        HStack(alignment: .top, spacing: 12) {
            guideBadge(item.icon)
            VStack(alignment: .leading, spacing: 3) {
                Text(item.title)
                    .font(.system(size: 15, weight: .bold))
                    .foregroundColor(Theme.text)
                Text(item.detail)
                    .font(.system(size: 13))
                    .foregroundColor(Theme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 14).fill(Theme.fill))
    }

    /// 아이콘 배지 — 이모지/SF Symbol 공용.
    @ViewBuilder
    private func guideBadge(_ icon: GuideIcon) -> some View {
        Group {
            switch icon {
            case .emoji(let e):
                Text(e).font(.system(size: 22))
            case .symbol(let name, let color):
                Image(systemName: name)
                    .font(.system(size: 19, weight: .semibold))
                    .foregroundColor(color)
            }
        }
        .frame(width: 44, height: 44)
        .background(RoundedRectangle(cornerRadius: 11).fill(Theme.fillElevated))
    }

    /// 색 의미 안내 (지뢰=빨강, 안전=초록)
    private var legend: some View {
        HStack(spacing: 16) {
            legendItem(color: mineRed, icon: "💣", text: "지뢰 확정")
            legendItem(color: safeGreen, icon: "✓", text: "안전 확정")
        }
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity)
        .background(RoundedRectangle(cornerRadius: 12).fill(Theme.fill))
    }

    private func legendItem(color: Color, icon: String, text: String) -> some View {
        HStack(spacing: 7) {
            RoundedRectangle(cornerRadius: 4)
                .fill(color.opacity(0.22))
                .overlay(RoundedRectangle(cornerRadius: 4).stroke(color, lineWidth: 1.5))
                .frame(width: 18, height: 18)
            Text(text)
                .font(.system(size: 12, weight: .semibold))
                .foregroundColor(Theme.text)
        }
    }

    private func lessonCard(_ lesson: TutoLesson) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                Text(lesson.badge)
                    .font(.system(size: 13, weight: .heavy, design: .rounded))
                    .foregroundColor(.black)
                    .padding(.horizontal, 9).padding(.vertical, 5)
                    .background(Capsule().fill(Color(red: 0.95, green: 0.78, blue: 0.30)))
                Text(lesson.title)
                    .font(.system(size: 17, weight: .bold))
                    .foregroundColor(.white)
            }

            Text(lesson.detail)
                .font(.system(size: 13))
                .foregroundColor(Theme.textSecondary)
                .fixedSize(horizontal: false, vertical: true)

            TutoBoardView(board: lesson.board)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 6)

            HStack(spacing: 7) {
                Image(systemName: "lightbulb.fill")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundColor(Color(red: 0.95, green: 0.78, blue: 0.30))
                Text(lesson.conclusion)
                    .font(.system(size: 13, weight: .bold))
                    .foregroundColor(.white)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.horizontal, 12).padding(.vertical, 10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 10).fill(Theme.bg))
        }
        .padding(16)
        .frame(maxWidth: .infinity)
        .background(RoundedRectangle(cornerRadius: 16).fill(Theme.fill))
    }
}

#Preview {
    TutorialView(onClose: {})
}
