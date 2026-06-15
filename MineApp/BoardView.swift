import SwiftUI

/// 보드 렌더링 (싱글·멀티 공용). 가용 영역에 맞춰 셀 크기를 정하고 그리드를 그린다.
struct BoardView: View {
    @ObservedObject var game: GameModel
    let flagMode: Bool

    private let maxCell: CGFloat = 64
    private let cellSpacing: CGFloat = 1.5
    private let boardPadding: CGFloat = 5
    private let boardFrame = Color(white: 0.16)

    private var gameEnded: Bool { game.state == .won || game.state == .lost }

    var body: some View {
        GeometryReader { geo in
            let cell = cellSize(in: geo.size)
            board(cell: cell)
                .frame(width: geo.size.width, height: geo.size.height, alignment: .center)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    /// 가용 영역(가로·세로)에 맞춰 보드 전체가 화면에 들어오도록 셀 크기 계산. 종횡비만 제한.
    private func cellSize(in size: CGSize) -> CGSize {
        let cols = CGFloat(game.cols)
        let rows = CGFloat(game.rows)
        let usableW = size.width  - boardPadding * 2 - cellSpacing * (cols - 1)
        let usableH = size.height - boardPadding * 2 - cellSpacing * (rows - 1)
        var w = min(maxCell, usableW / cols)
        var h = min(maxCell, usableH / rows)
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
}
