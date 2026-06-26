import SwiftUI

/// 보드 렌더링 (싱글·멀티 공용). 가용 영역에 맞춰 정사각형 셀 크기를 정하고 그리드를 그린다.
/// 확대는 사진 앱처럼 두 손가락 핀치 줌 + 드래그 패닝(ZoomableScrollView)으로 동작한다.
struct BoardView: View {
    @ObservedObject var game: GameModel
    let flagMode: Bool
    /// 확대 상태(버튼 ↔ 핀치 동기화). 기본값 바인딩이 필요 없는 호출부를 위해 옵셔널 처리.
    var zoomedIn: Binding<Bool>? = nil
    /// 자동깃발(아이템) 발동 대기 — 켜지면 셀 탭이 onProbe로 간다. (솔로 전용)
    var probeMode: Bool = false
    var onProbe: ((Int, Int) -> Void)? = nil

    private let maxCell: CGFloat = 64
    private let cellSpacing: CGFloat = 1.5
    private let boardPadding: CGFloat = 5
    private let boardFrame = Theme.boardFrame

    private var gameEnded: Bool { game.state == .won || game.state == .lost }

    var body: some View {
        GeometryReader { geo in
            ZoomableScrollView(zoomedIn: zoomedIn ?? .constant(false)) {
                board(side: fitSide(in: geo.size))
                    .frame(width: geo.size.width, height: geo.size.height, alignment: .center)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    /// 가용 영역(가로·세로) 안에 보드 전체가 들어오는 "정사각형" 셀 한 변의 길이.
    private func fitSide(in size: CGSize) -> CGFloat {
        let cols = CGFloat(game.cols)
        let rows = CGFloat(game.rows)
        let usableW = size.width  - boardPadding * 2 - cellSpacing * (cols - 1)
        let usableH = size.height - boardPadding * 2 - cellSpacing * (rows - 1)
        let side = min(usableW / cols, usableH / rows, maxCell)
        return max(side, 1)
    }

    private func board(side: CGFloat) -> some View {
        let cell = CGSize(width: side, height: side)
        return VStack(spacing: cellSpacing) {
            ForEach(game.grid.indices, id: \.self) { r in
                HStack(spacing: cellSpacing) {
                    ForEach(game.grid[r].indices, id: \.self) { c in
                        CellView(
                            cell: game.grid[r][c],
                            gameEnded: gameEnded,
                            flagMode: flagMode,
                            cellSize: cell,
                            onReveal: { game.reveal(r, c) },
                            onFlag: { game.toggleFlag(r, c) },
                            probeMode: probeMode,
                            onProbe: { onProbe?(r, c) }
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

/// 사진 앱처럼 두 손가락 핀치 줌 + 드래그 패닝을 제공하는 래퍼.
/// 1배에서는 화면에 꽉 맞고(패닝 없음), 핀치로 키우면 드래그로 이동할 수 있다.
/// `zoomedIn`은 확대 버튼과 핀치 줌 상태를 양방향으로 동기화한다.
struct ZoomableScrollView<Content: View>: UIViewRepresentable {
    @Binding var zoomedIn: Bool
    private let content: Content

    /// 버튼으로 확대했을 때 적용할 배율
    private let buttonZoomScale: CGFloat = 2.5
    private let maxZoomScale: CGFloat = 4.0

    init(zoomedIn: Binding<Bool>, @ViewBuilder content: () -> Content) {
        self._zoomedIn = zoomedIn
        self.content = content()
    }

    func makeUIView(context: Context) -> UIScrollView {
        let scrollView = UIScrollView()
        scrollView.delegate = context.coordinator
        scrollView.minimumZoomScale = 1.0
        scrollView.maximumZoomScale = maxZoomScale
        scrollView.bouncesZoom = true
        scrollView.showsVerticalScrollIndicator = false
        scrollView.showsHorizontalScrollIndicator = false
        scrollView.backgroundColor = .clear

        let hosted = context.coordinator.hostingController.view!
        hosted.translatesAutoresizingMaskIntoConstraints = false
        hosted.backgroundColor = .clear
        scrollView.addSubview(hosted)
        NSLayoutConstraint.activate([
            hosted.leadingAnchor.constraint(equalTo: scrollView.contentLayoutGuide.leadingAnchor),
            hosted.trailingAnchor.constraint(equalTo: scrollView.contentLayoutGuide.trailingAnchor),
            hosted.topAnchor.constraint(equalTo: scrollView.contentLayoutGuide.topAnchor),
            hosted.bottomAnchor.constraint(equalTo: scrollView.contentLayoutGuide.bottomAnchor),
            // 1배일 때 내용이 스크롤뷰 크기와 같도록 → 화면에 꽉 맞음
            hosted.widthAnchor.constraint(equalTo: scrollView.frameLayoutGuide.widthAnchor),
            hosted.heightAnchor.constraint(equalTo: scrollView.frameLayoutGuide.heightAnchor),
        ])
        return scrollView
    }

    func updateUIView(_ uiView: UIScrollView, context: Context) {
        context.coordinator.hostingController.rootView = content
        // 버튼으로 zoomedIn 이 바뀐 경우에만 줌 배율을 프로그램으로 적용(핀치 루프 방지)
        if zoomedIn != context.coordinator.appliedZoomedIn {
            context.coordinator.appliedZoomedIn = zoomedIn
            let target = zoomedIn ? buttonZoomScale : 1.0
            uiView.setZoomScale(target, animated: true)
        }
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(self)
    }

    final class Coordinator: NSObject, UIScrollViewDelegate {
        private let parent: ZoomableScrollView
        let hostingController: UIHostingController<Content>
        var appliedZoomedIn: Bool

        init(_ parent: ZoomableScrollView) {
            self.parent = parent
            self.hostingController = UIHostingController(rootView: parent.content)
            self.appliedZoomedIn = parent.zoomedIn
            super.init()
        }

        func viewForZooming(in scrollView: UIScrollView) -> UIView? {
            hostingController.view
        }

        func scrollViewDidZoom(_ scrollView: UIScrollView) {
            // 핀치로 줌이 바뀌면 버튼 상태(zoomedIn)도 따라가게 한다.
            let isZoomed = scrollView.zoomScale > 1.02
            appliedZoomedIn = isZoomed
            if parent.zoomedIn != isZoomed {
                DispatchQueue.main.async { self.parent.zoomedIn = isZoomed }
            }
        }
    }
}
