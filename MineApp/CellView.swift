import SwiftUI

struct CellView: View {
    let cell: Cell
    let gameEnded: Bool
    let onReveal: () -> Void
    let onFlag: () -> Void

    private let size: CGFloat = 28

    var body: some View {
        ZStack {
            background
            content
        }
        .frame(width: size, height: size)
        .contentShape(Rectangle())
        .onTapGesture { onReveal() }
        .overlay(RightClickCatcher(action: onFlag))
    }

    @ViewBuilder
    private var background: some View {
        if cell.isRevealed {
            Rectangle()
                .fill(cell.exploded ? Color.red : Color(white: 0.82))
                .border(Color(white: 0.65), width: 0.5)
        } else {
            RoundedRectangle(cornerRadius: 2)
                .fill(
                    LinearGradient(
                        colors: [Color(white: 0.96), Color(white: 0.76)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 2)
                        .stroke(Color(white: 0.55), lineWidth: 0.5)
                )
        }
    }

    @ViewBuilder
    private var content: some View {
        if cell.isFlagged && !cell.isRevealed {
            // 게임이 끝났는데 지뢰가 아닌 곳에 깃발이면 오답 표시
            if gameEnded && !cell.isMine {
                Text("❌").font(.system(size: 14))
            } else {
                Text("🚩").font(.system(size: 14))
            }
        } else if cell.isRevealed {
            if cell.isMine {
                Text("💣").font(.system(size: 14))
            } else if cell.adjacent > 0 {
                Text("\(cell.adjacent)")
                    .font(.system(size: 16, weight: .heavy, design: .rounded))
                    .foregroundColor(numberColor(cell.adjacent))
            }
        }
    }

    private func numberColor(_ n: Int) -> Color {
        switch n {
        case 1: return .blue
        case 2: return Color(red: 0.0, green: 0.5, blue: 0.0)
        case 3: return .red
        case 4: return Color(red: 0.0, green: 0.0, blue: 0.5)
        case 5: return Color(red: 0.5, green: 0.0, blue: 0.0)
        case 6: return .teal
        case 7: return .black
        default: return Color(white: 0.35)
        }
    }
}
