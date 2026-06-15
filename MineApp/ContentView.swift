import SwiftUI

struct ContentView: View {
    @StateObject private var game = GameModel()
    @State private var flagMode = false        // 깃발 모드: 탭=깃발, 길게=칸 열기
    @State private var showDifficulty = true   // 난이도 탭: 대기/승리 시 표시, 플레이/패배 시 숨김
    @State private var showLossPopup = false   // 패배 시 재시도 팝업

    // 셀 크기는 가용 영역(가로·세로)에 맞춰 화면에 다 보이도록 채운다(스크롤 없음).
    private let maxCell: CGFloat = 64
    private let cellSpacing: CGFloat = 1.5
    private let boardPadding: CGFloat = 5
    private let contentMaxWidth: CGFloat = 460

    // MARK: 다크 테마 색상
    private let appBackground = Color(red: 0.07, green: 0.08, blue: 0.10)
    private let boardFrame = Color(white: 0.16)

    private var gameEnded: Bool {
        game.state == .won || game.state == .lost
    }

    var body: some View {
        VStack(spacing: 12) {
            if showDifficulty {
                difficultyPicker
                    .transition(.move(edge: .top).combined(with: .opacity))
            }
            header
            boardArea
            statusText
        }
        .padding(.horizontal, 8)
        .padding(.top, 10)
        .padding(.bottom, 14)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(appBackground.ignoresSafeArea())
        .overlay {
            if showLossPopup { lossPopup }
        }
        .onChange(of: game.state) { _, newValue in
            // 시작(playing)·패배(lost) 시 난이도 탭을 접는다. 대기/승리 시 펼치고,
            // 패배 시에는 탭 대신 재시도 팝업을 띄운다.
            withAnimation(.easeInOut(duration: 0.25)) {
                showDifficulty = (newValue == .ready || newValue == .won)
                showLossPopup = (newValue == .lost)
            }
            switch newValue {
            case .won:  Haptics.notify(.success)
            case .lost: Haptics.notify(.error)
            default:    break
            }
        }
    }

    /// 난이도 선택 — 대기/승패 시에만 표시(플레이 중 숨김)
    private var difficultyPicker: some View {
        Picker("난이도", selection: $game.difficulty) {
            ForEach(Difficulty.allCases) { d in
                Text(d.rawValue).tag(d)
            }
        }
        .pickerStyle(.segmented)
        .labelsHidden()
        .frame(maxWidth: contentMaxWidth)
    }

    // MARK: 상단 패널 (지뢰 카운터 / 리셋 / 타이머)

    private var header: some View {
        HStack(spacing: 0) {
            counter(game.minesRemaining)
            Spacer(minLength: 8)
            HStack(spacing: 12) {
                faceButton
                flagToggleButton
            }
            Spacer(minLength: 8)
            counter(game.elapsed)
        }
        .frame(maxWidth: contentMaxWidth)
    }

    /// 새 게임(표정) 버튼
    private var faceButton: some View {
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

    // MARK: 보드 — 보드 전체가 화면에 들어오도록 셀 크기를 맞춘다(스크롤 없음)

    private var boardArea: some View {
        GeometryReader { geo in
            let cell = cellSize(in: geo.size)
            board(cell: cell)
                .frame(width: geo.size.width, height: geo.size.height, alignment: .center)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    /// 깃발 모드 전환 버튼 (켜면 탭=깃발 / 길게=칸 열기). 헤더의 얼굴 버튼 옆에 위치.
    private var flagToggleButton: some View {
        Button {
            Haptics.tap()
            flagMode.toggle()
        } label: {
            Image(systemName: "flag.fill")
                .font(.system(size: 22, weight: .bold))
                .foregroundColor(flagMode ? .white : Color(white: 0.5))
                .frame(width: 50, height: 50)
                .background(
                    RoundedRectangle(cornerRadius: 10).fill(flagMode
                        ? Color(red: 0.90, green: 0.30, blue: 0.24)
                        : Color(white: 0.20))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 10).stroke(flagMode
                        ? Color(red: 1.0, green: 0.55, blue: 0.45)
                        : Color(white: 0.34),
                        lineWidth: 1.5)
                )
                .shadow(color: flagMode
                        ? Color(red: 0.90, green: 0.30, blue: 0.24).opacity(0.5)
                        : .clear,
                        radius: 6)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(flagMode ? "깃발 모드 켜짐" : "깃발 모드 꺼짐")
        .animation(.easeInOut(duration: 0.15), value: flagMode)
    }

    /// 가용 영역(너비·높이)에 맞춰 보드 전체가 화면에 들어오도록 셀 크기를 계산.
    /// 칸이 많아도(고급 등) 스크롤 없이 다 보이도록 줄이고, 종횡비만 제한한다.
    private func cellSize(in size: CGSize) -> CGSize {
        let cols = CGFloat(game.cols)
        let rows = CGFloat(game.rows)
        let usableW = size.width  - boardPadding * 2 - cellSpacing * (cols - 1)
        let usableH = size.height - boardPadding * 2 - cellSpacing * (rows - 1)
        var w = min(maxCell, usableW / cols)
        var h = min(maxCell, usableH / rows)
        // 한 변이 다른 변의 1.35배를 넘지 않도록 (셀 모양 유지)
        let ratio: CGFloat = 1.35
        if h > w * ratio { h = w * ratio }
        else if w > h * ratio { w = h * ratio }
        return CGSize(width: max(w, 1), height: max(h, 1))
    }

    private func board(cell: CGSize) -> some View {
        VStack(spacing: cellSpacing) {
            ForEach(game.grid.indices, id: \.self) { r in
                HStack(spacing: cellSpacing) {
                    ForEach(game.grid[r].indices, id: \.self) { c in
                        CellView(
                            cell: game.grid[r][c],
                            gameEnded: gameEnded,
                            flagMode: flagMode,
                            cellSize: cell,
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

    // MARK: 패배 팝업 (재시도)

    private var lossPopup: some View {
        ZStack {
            Color.black.opacity(0.6)
                .ignoresSafeArea()

            VStack(spacing: 14) {
                Text("💥").font(.system(size: 54))
                Text("지뢰를 밟았어요!")
                    .font(.system(size: 21, weight: .bold))
                    .foregroundColor(.white)
                Text("다시 도전해 볼까요?")
                    .font(.system(size: 14))
                    .foregroundColor(Color(white: 0.6))

                Button {
                    Haptics.tap()
                    game.newGame()
                } label: {
                    Text("다시 도전")
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundColor(.white)
                        .frame(maxWidth: .infinity)
                        .frame(height: 50)
                        .background(
                            RoundedRectangle(cornerRadius: 12)
                                .fill(Color(red: 0.90, green: 0.30, blue: 0.24))
                        )
                }
                .buttonStyle(.plain)
                .padding(.top, 6)

                Button {
                    withAnimation(.easeInOut(duration: 0.2)) { showLossPopup = false }
                } label: {
                    Text("보드 보기")
                        .font(.system(size: 14, weight: .medium))
                        .foregroundColor(Color(white: 0.6))
                }
                .buttonStyle(.plain)
            }
            .padding(26)
            .frame(maxWidth: 300)
            .background(
                RoundedRectangle(cornerRadius: 20)
                    .fill(Color(white: 0.15))
                    .overlay(RoundedRectangle(cornerRadius: 20).stroke(Color(white: 0.28), lineWidth: 1))
            )
            .padding(36)
        }
        .transition(.opacity)
    }
}

#Preview {
    ContentView()
        .preferredColorScheme(.dark)
}
