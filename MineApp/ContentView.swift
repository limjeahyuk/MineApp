import SwiftUI

struct ContentView: View {
    @StateObject private var game = GameModel()
    @State private var flagMode = false   // 깃발 모드: 탭=깃발, 길게=칸 열기

    // 셀 크기는 화면 너비에 맞춰 가변. 탭하기 좋은 최소/최대 범위로 제한한다.
    private let minCell: CGFloat = 22
    private let maxCell: CGFloat = 38
    private let cellSpacing: CGFloat = 1.5
    private let boardPadding: CGFloat = 6
    private let contentMaxWidth: CGFloat = 460

    // MARK: 다크 테마 색상
    private let appBackground = Color(red: 0.07, green: 0.08, blue: 0.10)
    private let boardFrame = Color(white: 0.16)
    private let panel = Color(white: 0.14)

    private var gameEnded: Bool {
        game.state == .won || game.state == .lost
    }

    var body: some View {
        VStack(spacing: 16) {
            Picker("난이도", selection: $game.difficulty) {
                ForEach(Difficulty.allCases) { d in
                    Text(d.rawValue).tag(d)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .frame(maxWidth: contentMaxWidth)

            header
            boardArea
            statusText
        }
        .padding(.horizontal, 14)
        .padding(.top, 12)
        .padding(.bottom, 18)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(appBackground.ignoresSafeArea())
        .onChange(of: game.state) { _, newValue in
            switch newValue {
            case .won:  Haptics.notify(.success)
            case .lost: Haptics.notify(.error)
            default:    break
            }
        }
    }

    // MARK: 상단 패널 (지뢰 카운터 / 리셋 / 타이머)

    private var header: some View {
        HStack(spacing: 0) {
            counter(game.minesRemaining)
            Spacer(minLength: 12)
            Button {
                Haptics.tap()
                game.newGame()
            } label: {
                Text(face)
                    .font(.system(size: 30))
                    .frame(width: 56, height: 50)
                    .background(
                        RoundedRectangle(cornerRadius: 10)
                            .fill(Color(white: 0.20))
                            .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color(white: 0.34)))
                    )
            }
            .buttonStyle(.plain)
            Spacer(minLength: 12)
            counter(game.elapsed)
        }
        .frame(maxWidth: contentMaxWidth)
    }

    private var face: String {
        switch game.state {
        case .won: return "😎"
        case .lost: return "😵"
        default: return "🙂"
        }
    }

    private func counter(_ value: Int) -> some View {
        Text(String(format: "%03d", min(999, max(-99, value))))
            .font(.system(size: 26, weight: .bold, design: .monospaced))
            .foregroundColor(Color(red: 1.0, green: 0.23, blue: 0.19))
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .background(Color.black)
            .clipShape(RoundedRectangle(cornerRadius: 6))
            .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color(white: 0.25), lineWidth: 1))
    }

    // MARK: 보드 — 화면에 맞춰 셀 크기를 정하고, 넘치면 양방향 스크롤

    private var boardArea: some View {
        GeometryReader { geo in
            let cell = cellSize(forWidth: geo.size.width)
            ScrollView([.horizontal, .vertical], showsIndicators: false) {
                board(cell: cell)
                    .frame(
                        minWidth: geo.size.width,
                        minHeight: geo.size.height,
                        alignment: .center
                    )
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .overlay(alignment: .bottomTrailing) {
            flagToggleButton
                .padding(.trailing, 6)
                .padding(.bottom, 10)
        }
    }

    /// 깃발 모드 전환 버튼 (켜면 탭=깃발 / 길게=칸 열기)
    private var flagToggleButton: some View {
        Button {
            Haptics.tap()
            flagMode.toggle()
        } label: {
            Image(systemName: "flag.fill")
                .font(.system(size: 23, weight: .bold))
                .foregroundColor(flagMode ? .white : Color(white: 0.55))
                .frame(width: 58, height: 58)
                .background(
                    Circle().fill(flagMode
                                  ? Color(red: 0.90, green: 0.30, blue: 0.24)
                                  : Color(white: 0.18))
                )
                .overlay(
                    Circle().stroke(flagMode
                                    ? Color(red: 1.0, green: 0.55, blue: 0.45)
                                    : Color(white: 0.32),
                                    lineWidth: 1.5)
                )
                .shadow(color: flagMode
                        ? Color(red: 0.90, green: 0.30, blue: 0.24).opacity(0.55)
                        : .clear,
                        radius: 9)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(flagMode ? "깃발 모드 켜짐" : "깃발 모드 꺼짐")
        .animation(.easeInOut(duration: 0.15), value: flagMode)
    }

    /// 현재 난이도의 열 수가 주어진 너비에 들어가도록 셀 크기를 계산(최소/최대 제한)
    private func cellSize(forWidth width: CGFloat) -> CGFloat {
        let cols = CGFloat(game.cols)
        let usable = width - boardPadding * 2 - cellSpacing * (cols - 1)
        let fit = usable / cols
        return min(maxCell, max(minCell, fit))
    }

    private func board(cell: CGFloat) -> some View {
        VStack(spacing: cellSpacing) {
            ForEach(game.grid.indices, id: \.self) { r in
                HStack(spacing: cellSpacing) {
                    ForEach(game.grid[r].indices, id: \.self) { c in
                        CellView(
                            cell: game.grid[r][c],
                            gameEnded: gameEnded,
                            flagMode: flagMode,
                            size: cell,
                            onReveal: { game.reveal(r, c) },
                            onFlag: { game.toggleFlag(r, c) }
                        )
                    }
                }
            }
        }
        .padding(boardPadding)
        .background(boardFrame)
        .clipShape(RoundedRectangle(cornerRadius: 8))
    }

    @ViewBuilder
    private var statusText: some View {
        Group {
            switch game.state {
            case .won:  Text("🎉 클리어! 새 게임을 시작하려면 얼굴을 누르세요.")
            case .lost: Text("💥 지뢰를 밟았어요. 얼굴을 눌러 다시 도전!")
            default:
                if flagMode {
                    Text("🚩 깃발 모드 · 탭: 깃발 꽂기 · 길게 누르기: 칸 열기")
                } else {
                    Text("탭: 칸 열기 · 길게 누르기: 깃발 · 숫자 탭: 주변 일괄 열기")
                }
            }
        }
        .font(.system(size: 13, weight: .medium))
        .foregroundColor(Color(white: 0.62))
        .multilineTextAlignment(.center)
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: contentMaxWidth)
    }
}

#Preview {
    ContentView()
        .preferredColorScheme(.dark)
}
