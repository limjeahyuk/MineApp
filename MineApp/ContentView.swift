import SwiftUI

struct ContentView: View {
    @StateObject private var game = GameModel()

    private var gameEnded: Bool {
        game.state == .won || game.state == .lost
    }

    var body: some View {
        VStack(spacing: 12) {
            Picker("난이도", selection: $game.difficulty) {
                ForEach(Difficulty.allCases) { d in
                    Text(d.rawValue).tag(d)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .frame(maxWidth: 320)

            header
            board

            statusText
                .font(.system(size: 13, weight: .medium))
                .foregroundColor(.secondary)
        }
        .padding(16)
        .background(Color(white: 0.88))
    }

    // MARK: 상단 패널 (지뢰 카운터 / 리셋 / 타이머)

    private var header: some View {
        HStack {
            counter(game.minesRemaining)
            Spacer()
            Button(action: { game.newGame() }) {
                Text(face)
                    .font(.system(size: 30))
                    .frame(width: 44, height: 40)
                    .background(
                        RoundedRectangle(cornerRadius: 6)
                            .fill(Color(white: 0.8))
                            .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color(white: 0.55)))
                    )
            }
            .buttonStyle(.plain)
            Spacer()
            counter(game.elapsed)
        }
        .padding(.horizontal, 6)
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
            .foregroundColor(.red)
            .padding(.horizontal, 10)
            .padding(.vertical, 3)
            .background(Color.black)
            .clipShape(RoundedRectangle(cornerRadius: 4))
    }

    // MARK: 보드

    private var board: some View {
        VStack(spacing: 1) {
            ForEach(game.grid.indices, id: \.self) { r in
                HStack(spacing: 1) {
                    ForEach(game.grid[r].indices, id: \.self) { c in
                        CellView(
                            cell: game.grid[r][c],
                            gameEnded: gameEnded,
                            onReveal: { game.reveal(r, c) },
                            onFlag: { game.toggleFlag(r, c) }
                        )
                    }
                }
            }
        }
        .padding(5)
        .background(Color(white: 0.7))
        .clipShape(RoundedRectangle(cornerRadius: 4))
    }

    @ViewBuilder
    private var statusText: some View {
        switch game.state {
        case .won:  Text("🎉 클리어! 새 게임을 시작하려면 얼굴을 누르세요.")
        case .lost: Text("💥 지뢰를 밟았어요. 다시 도전!")
        default:    Text("좌클릭: 열기 · 우클릭: 깃발 · 숫자 클릭: 주변 일괄 열기")
        }
    }
}

#Preview {
    ContentView()
}
