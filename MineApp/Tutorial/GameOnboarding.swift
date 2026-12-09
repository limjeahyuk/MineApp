import SwiftUI

// MARK: - 게임별 온보딩(연습 보드)

/// 연습 보드를 따로 가진 게임 종류 — 첫 진입 때 한 번 자동으로, 이후엔 ? 버튼으로 다시 볼 수 있다.
enum OnboardKind: String, Identifiable {
    case solo, mine, treasure, touch
    var id: String { rawValue }

    init(_ launch: GameLaunch) {
        switch launch {
        case .solo:                                          self = .solo
        case .quickRace, .bot, .hostRoom, .joinRoom:         self = .mine
        case .treasureSolo, .treasureOnline:                 self = .treasure
        case .touchOnline:                                   self = .touch
        }
    }

    private var key: String { "onboarded.\(rawValue)" }
    var seen: Bool { UserDefaults.standard.bool(forKey: key) }
    func markSeen() { UserDefaults.standard.set(true, forKey: key) }


    var script: PracticeScript {
        switch self {
        case .solo:
            return PracticeScript(emoji: "🙂", title: "솔로",
                                  rows: 6, cols: 5, mines: Self.basicMines,
                                  steps: Self.basicSteps + [
                PStep(action: .info, title: "🎉 클리어!",
                      detail: "지뢰가 아닌 칸을 모두 열면 승리예요. 더 많은 공식은 홈의 가이드에 있어요."),
            ])

        case .mine:
            return PracticeScript(emoji: "💣", title: "지뢰찾기 대전",
                                  rows: 6, cols: 5, mines: Self.basicMines,
                                  steps: Self.basicSteps + [
                PStep(action: .info, title: "같은 보드, 세 가지 승부",
                      detail: "🏃 스피드: 안전한 칸을 먼저 다 열면 승리\n"
                            + "⚔️ 지뢰 대결: 방금처럼 깃발로 맞힌 지뢰 +1, 틀린 깃발 −1\n"
                            + "🤝 합동: 둘이 함께 열고, 누구든 지뢰를 밟으면 함께 패배"),
            ])

        // 7×7 — 왼쪽 위 구석에서 출발해 가운데 💎까지. 지뢰를 일부러 밟아 '도로 닫힘'을 겪어 본다.
        case .treasure:
            return PracticeScript(
                emoji: "💎", title: "보물찾기",
                rows: 7, cols: 7,
                mines: [PPos(r: 6, c: 0), PPos(r: 3, c: 4), PPos(r: 1, c: 4), PPos(r: 2, c: 2), PPos(r: 3, c: 2)],
                startOpen: PPos(r: 0, c: 0), treasure: PPos(r: 3, c: 3),
                frontierOnly: true, mineResetRadius: 2,
                steps: [
                    PStep(action: .tap(PPos(r: 6, c: 2)), title: "열린 칸 옆만 열 수 있어요",
                          detail: "내 출발 구석(왼쪽 위)은 처음부터 열려 있어요. 금색 테두리 칸(이미 연 칸 옆)만 열 수 있어요. 반짝이는 칸을 열어 길을 이어가세요."),
                    PStep(action: .tap(PPos(r: 6, c: 0)), title: "지뢰를 밟으면? 일부러 밟아봐요",
                          detail: "반짝이는 칸은 지뢰예요. 밟아도 게임오버는 아니니 눌러보세요!"),
                    PStep(action: .tap(PPos(r: 4, c: 0)), title: "주변이 도로 닫혔어요",
                          detail: "지뢰를 밟으면 주변 5×5 칸이 다시 닫혀서 그만큼 시간을 잃어요. 반짝이는 칸을 열어 길을 다시 뚫으세요."),
                    PStep(action: .tap(PPos(r: 3, c: 3)), title: "가운데 보물을 열어요",
                          detail: "💎 보물 칸이 금색 테두리 안에 들어왔어요. 먼저 여는 사람이 승리!"),
                    PStep(action: .info, title: "🎉 보물 발견!",
                          detail: "온라인에선 상대가 반대편 구석에서 출발해요. 가운데로 갈수록 지뢰가 빽빽하고, 온라인에선 지뢰를 5번 밟으면 패배예요."),
                ])

        // 8×8 — 안개 속에서 오른쪽 위의 파트너 쪽으로 파 들어가, 파트너 칸과 맞닿으면 성공.
        case .touch:
            return PracticeScript(
                emoji: "🤝", title: "너에게 닿기를",
                rows: 8, cols: 8,
                mines: [PPos(r: 1, c: 3), PPos(r: 2, c: 6), PPos(r: 3, c: 2), PPos(r: 4, c: 0), PPos(r: 4, c: 5),
                        PPos(r: 5, c: 4), PPos(r: 6, c: 6), PPos(r: 6, c: 7), PPos(r: 7, c: 2)],
                startOpen: PPos(r: 7, c: 0), partnerStart: PPos(r: 0, c: 7),
                partnerFlags: [PPos(r: 1, c: 3)], megaphones: [PPos(r: 3, c: 4)],
                frontierOnly: true, fogRadius: 2,
                steps: [
                    PStep(action: .tap(PPos(r: 5, c: 2)), title: "안개 속에서 길 뚫기",
                          detail: "내가 연 칸 주변만 보이고 나머지는 구름이에요. 파트너는 오른쪽 위 어딘가에 있어요. 반짝이는 칸을 열어 다가가세요."),
                    PStep(action: .tap(PPos(r: 3, c: 4)), title: "숨은 확성기 찾기",
                          detail: "반짝이는 칸을 열어보세요. 확성기 📣 칸을 열면 파트너 화면에 '여기서 울렸어요' 방향 화살표가 떠요."),
                    PStep(action: .tap(PPos(r: 2, c: 4)), title: "주황색 = 파트너",
                          detail: "안개 안에 파트너가 연 칸과 깃발(주황)이 보여요. 내 칸이 파트너 칸과 위·아래·옆으로 맞닿으면 만나요!"),
                    PStep(action: .info, title: "🎉 만났어요!",
                          detail: "둘 다 성공! 걸린 시간이 협동 랭킹에 올라가요. 지뢰를 밟으면 1.5초 멈추고 파트너 깃발 1개가 빠지니 조심하세요."),
                ])
        }
    }

    // 6×5 기본 조작 보드 — (5,0) 탭 → 오른쪽 위만 닫힌 채 남는다.
    // (0,1)의 '1'이 가리키는 닫힌 칸은 (0,2)뿐 → 지뢰. 깃발 후 (1,3)의 '1'을 탭하면 남은 4칸이 열려 클리어.
    private static let basicMines: Set<PPos> = [PPos(r: 0, c: 2), PPos(r: 3, c: 4)]

    private static let basicSteps: [PStep] = [
        PStep(action: .tap(PPos(r: 5, c: 0)), title: "칸을 탭해서 열어보세요",
              detail: "반짝이는 칸을 탭하세요. 첫 칸은 절대 지뢰가 아니라서, 주변 빈 칸이 한꺼번에 열려요."),
        PStep(action: .flagMode, title: "깃발 모드를 켜보세요",
              detail: "맨 위 '1' 주변에 닫힌 칸은 딱 하나뿐이에요. 그러니 그 칸이 지뢰! 위의 깃발 버튼을 눌러 깃발 모드를 켜세요.",
              hint: PPos(r: 0, c: 1)),
        PStep(action: .flag(PPos(r: 0, c: 2)), title: "지뢰 칸에 깃발을 꽂으세요",
              detail: "반짝이는 칸을 탭하면 깃발이 꽂혀요. (깃발 모드를 끈 상태에선 길게 눌러도 꽂혀요.)",
              hint: PPos(r: 0, c: 1)),
        PStep(action: .chord(PPos(r: 1, c: 3)), title: "숫자를 탭해 한꺼번에 열기",
              detail: "이 '1' 주변 지뢰는 이미 깃발로 찾았어요. 숫자를 탭하면 남은 닫힌 칸이 한 번에 열려요."),
    ]
}

/// 모드 카드/탭 모서리의 작은 ? 버튼 — 누르면 그 모드의 연습 보드를 연다.
struct PracticeHelpButton: View {
    let action: () -> Void

    var body: some View {
        Button {
            Haptics.tap()
            action()
        } label: {
            Image(systemName: "questionmark")
                .font(.system(size: 9, weight: .heavy))
                .foregroundColor(Theme.text)
                .frame(width: 18, height: 18)
                .background(Circle().fill(Theme.fillElevated))
                .overlay(Circle().stroke(Theme.border, lineWidth: 1))
                .padding(5)                 // 누르기 쉽게 터치 영역을 넓힌다
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("연습해 보기")
    }
}
