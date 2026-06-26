import SwiftUI

/// "너에게 닿기를" 보드 — 안개(fog) 렌더링.
/// 내가 연 칸 기준 거리(fogRadius) 안만 보이고, 그 밖은 구름으로 가린다.
/// 상대가 연 칸/깃발이 내 안개 안에 들어오면 보여서 "근처에 누가 왔다"를 알아챌 수 있다.
///
/// 시작점이 랜덤이라 보물찾기처럼 뒤집지 않고, 처음에 내 시작점이 화면 중앙에 오도록 스크롤한다.
/// 보드를 감싼 실제 UIScrollView를 찾아 넘겨준다.
/// scrollTo는 2축 LazyVGrid에서 시작 셀이 아직 생성 전이면 빗나가므로, 셀 크기가 고정인 점을 이용해
/// contentOffset을 직접 계산·설정한다(LazyVGrid는 contentSize를 레이아웃 직후 정확히 보고하므로 결정적).
private struct ScrollViewFinder: UIViewRepresentable {
    let onFound: (UIScrollView) -> Void
    func makeUIView(context: Context) -> UIView {
        let v = UIView(frame: .zero)
        v.isUserInteractionEnabled = false
        DispatchQueue.main.async { [weak v] in
            var s = v?.superview
            while let cur = s {
                if let sv = cur as? UIScrollView { onFound(sv); break }
                s = cur.superview
            }
        }
        return v
    }
    func updateUIView(_ uiView: UIView, context: Context) {}
}

struct TouchBoardView: View {
    @ObservedObject var game: TouchModel
    let flagMode: Bool
    /// 파트너가 울린 확성기 — 방향 화살표로 표시(없으면 비어 있음).
    var pings: [TouchRaceViewModel.Ping] = []
    /// 자동깃발 발동 대기 — 켜지면 보이는 숫자칸 탭이 onProbe로 간다(모델 좌표).
    var probeMode: Bool = false
    var onProbe: ((Int, Int) -> Void)? = nil
    /// 복기 모드 — 게임이 끝난 뒤 안개를 모두 걷어 두 사람이 연 길과 만난 지점을 보여준다.
    var reveal: Bool = false

    @State private var shakeAmount: CGFloat = 0
    @State private var scroller: UIScrollView?   // 보드를 감싼 실제 스크롤뷰(파인더가 채움)
    @State private var didCenter = false         // 시작점을 중앙에 한 번 맞췄으면 true → 이후 사용자 스크롤 존중

    private let cell: CGFloat = 30
    private let gold = Color(red: 0.95, green: 0.78, blue: 0.30)
    private let oppColor = Color(red: 0.95, green: 0.45, blue: 0.30)
    private let fogColor = Color(red: 0.58, green: 0.63, blue: 0.72)

    private var columns: [GridItem] {
        Array(repeating: GridItem(.fixed(cell), spacing: 1), count: game.size)
    }

    var body: some View {
        ScrollView([.horizontal, .vertical], showsIndicators: true) {
            LazyVGrid(columns: columns, spacing: 1) {
                ForEach(0..<(game.size * game.size), id: \.self) { idx in
                    cellView(idx / game.size, idx % game.size).id(idx)
                }
            }
            .padding(3)
            // 보드를 감싼 UIScrollView를 찾아 둔다(찾으면 시작점 중앙 정렬 시도).
            .background(ScrollViewFinder { sv in
                guard scroller !== sv else { return }
                scroller = sv
                centerStart()
            })
            // 폭발 효과 — 보드 콘텐츠 위에 올려 스크롤과 함께 움직이게 한다.
            .overlay(alignment: .topLeading) {
                ForEach(game.blasts) { b in
                    TouchBlast(cell: cell)
                        .position(cellCenter(b.r, b.c))
                        .allowsHitTesting(false)
                }
                // 복기 모드: 두 사람이 처음 맞닿은 칸을 펄스 링으로 강조한다.
                if reveal, let m = game.meetPoint {
                    MeetMarker(cell: cell)
                        .position(cellCenter(m.0, m.1))
                        .allowsHitTesting(false)
                }
            }
        }
        // 복기 진입 시 만난 지점(없으면 내 시작점)으로 이동한다.
        .onChange(of: reveal) { _, on in
            guard on else { return }
            let t = game.meetPoint ?? game.myStart
            centerCamera(t.0, t.1, animated: true)
        }
        .onAppear { centerStart() }
        .background(RoundedRectangle(cornerRadius: 12).fill(Theme.boardFrame))
        .clipShape(RoundedRectangle(cornerRadius: 12))
        .overlay(alignment: .top) { pingBanner }
        .modifier(TouchShake(animatableData: shakeAmount))
        .onChange(of: game.minesHit) { _, _ in
            withAnimation(.linear(duration: 0.4)) { shakeAmount += 1 }
        }
    }

    private func cellCenter(_ r: Int, _ c: Int) -> CGPoint {
        let step = cell + 1
        return CGPoint(x: 3 + CGFloat(c) * step + cell / 2,
                       y: 3 + CGFloat(r) * step + cell / 2)
    }

    // MARK: 카메라 (시작점/만난지점 중앙 정렬)

    /// 내 시작점(열린 칸)을 화면 정중앙으로. 스크롤뷰·레이아웃이 준비될 때까지 잠깐 재시도하고,
    /// 한 번 맞추면(didCenter) 멈춰서 이후 사용자의 자유 스크롤을 방해하지 않는다.
    private func centerStart(_ tries: Int = 0) {
        guard !didCenter else { return }
        guard let sv = scroller, sv.bounds.width > 0, sv.contentSize.width > 0 else {
            if tries < 40 {   // 최대 ~4초까지 준비 대기
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { centerStart(tries + 1) }
            }
            return
        }
        centerCamera(game.myStart.0, game.myStart.1, animated: false)
        didCenter = true
    }

    /// (r,c) 셀의 중심이 보이는 영역의 정중앙에 오도록 contentOffset을 직접 설정한다.
    private func centerCamera(_ r: Int, _ c: Int, animated: Bool) {
        guard let sv = scroller, sv.bounds.width > 0, sv.contentSize.width > 0 else { return }
        let p = cellCenter(r, c)                       // 콘텐츠 좌표계의 셀 중심
        let inset = sv.adjustedContentInset
        let visW = sv.bounds.width - inset.left - inset.right
        let visH = sv.bounds.height - inset.top - inset.bottom
        var x = p.x - inset.left - visW / 2
        var y = p.y - inset.top - visH / 2
        let maxX = max(-inset.left, sv.contentSize.width + inset.right - sv.bounds.width)
        let maxY = max(-inset.top,  sv.contentSize.height + inset.bottom - sv.bounds.height)
        x = min(max(x, -inset.left), maxX)
        y = min(max(y, -inset.top),  maxY)
        sv.setContentOffset(CGPoint(x: x, y: y), animated: animated)
    }

    @ViewBuilder
    private func cellView(_ r: Int, _ c: Int) -> some View {
        let d = game.grid[r][c]
        let vis = reveal || game.isVisible(r, c)   // 복기 중엔 안개를 무시하고 전부 보인다
        let frontier = vis && !reveal && !d.isRevealed && game.isFrontier(r, c)
        ZStack {
            RoundedRectangle(cornerRadius: 3)
                .fill(vis ? fillColor(d) : fogColor)
                .overlay(
                    RoundedRectangle(cornerRadius: 3)
                        .stroke(frontier ? gold.opacity(0.9) : Color.clear,
                                lineWidth: frontier ? 1.6 : 0)
                )
            if vis { cellLabel(d) }
        }
        .frame(width: cell, height: cell)
        .contentShape(Rectangle())
        .onTapGesture {
            guard vis else { return }            // 구름 너머는 만질 수 없다
            if probeMode { onProbe?(r, c) }      // 자동깃발 발동: 보이는 숫자칸 주변 지뢰에 깃발
            else if d.isRevealed { game.chord(r, c) }
            else if flagMode { game.toggleFlag(r, c) }
            else { game.tap(r, c) }
        }
        .onLongPressGesture(minimumDuration: 0.25) {
            guard vis, !probeMode, !d.isRevealed else { return }
            if flagMode { game.tap(r, c) } else { game.toggleFlag(r, c) }
        }
    }

    private func fillColor(_ d: TouchModel.TCell) -> Color {
        if d.isRevealed {
            if d.exploded { return Color.red.opacity(0.30) }
            if d.isMegaphone { return gold.opacity(0.30) }
            // 상대가 연 칸은 상대 색으로 → 안개 안에서 보이면 "근처에 왔다"는 신호.
            return d.owner == .opponent ? oppColor.opacity(0.32) : Theme.cellRevealed
        }
        return Theme.cellClosedTop
    }

    @ViewBuilder
    private func cellLabel(_ d: TouchModel.TCell) -> some View {
        if d.isRevealed {
            if d.exploded {
                Text("💣").font(.system(size: cell * 0.5))
            } else if d.isMegaphone {
                Text("📣").font(.system(size: cell * 0.55))
            } else if d.adjacent > 0 {
                Text("\(d.adjacent)")
                    .font(.system(size: cell * 0.5, weight: .heavy, design: .rounded))
                    .foregroundColor(numberColor(d.adjacent))
            }
        } else if d.isFlagged {
            if d.isGolden {
                Image(systemName: "flag.fill")                         // 변환기로 만든 황금지뢰 — 금색 깃발
                    .font(.system(size: cell * 0.5, weight: .black))
                    .foregroundColor(gold)
                    .shadow(color: gold.opacity(0.7), radius: cell * 0.06)
            } else {
                Text("🚩").font(.system(size: cell * 0.5))             // 내 깃발
            }
        } else if d.oppFlagged {
            Image(systemName: "flag.fill")                             // 상대 깃발 — 다른 색 신호
                .font(.system(size: cell * 0.46))
                .foregroundColor(oppColor)
        }
    }

    // MARK: 확성기 방향 화살표

    @ViewBuilder
    private var pingBanner: some View {
        if !pings.isEmpty {
            VStack(spacing: 6) {
                ForEach(pings) { p in
                    HStack(spacing: 8) {
                        if p.mine {
                            // 내가 울린 사이렌 — 위치는 내가 아니까 화살표 없이 확인만.
                            Text("📣 사이렌을 울렸어요! 파트너에게 알렸어요")
                                .font(.system(size: 13, weight: .bold))
                        } else {
                            Image(systemName: "location.north.fill")
                                .font(.system(size: 15, weight: .bold))
                                .rotationEffect(.radians(heading(to: p)))
                            Text("📣 파트너가 이쪽에서 울렸어요")
                                .font(.system(size: 13, weight: .bold))
                        }
                    }
                    .foregroundColor(.white)
                    .padding(.horizontal, 14).padding(.vertical, 8)
                    .background(Capsule().fill(gold.opacity(0.92)))
                }
            }
            .padding(.top, 10)
            .allowsHitTesting(false)
            .transition(.move(edge: .top).combined(with: .opacity))
        }
    }

    /// 내 시작점에서 확성기 쪽을 향하는 각도(화면 위=0, 시계방향).
    private func heading(to p: TouchRaceViewModel.Ping) -> Double {
        let dr = Double(p.r - game.myStart.0)
        let dc = Double(p.c - game.myStart.1)
        return atan2(dc, -dr)
    }

    /// CellView/보물찾기와 동일한 숫자 색(라이트/다크 적응형).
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

/// 복기 화면에서 "두 사람이 처음 만난 칸"을 가리키는 펄스 링 + 🤝.
private struct MeetMarker: View {
    let cell: CGFloat
    @State private var pulse = false
    private let accent = Color(red: 0.40, green: 0.70, blue: 0.55)

    var body: some View {
        ZStack {
            Circle()
                .stroke(accent, lineWidth: 3)
                .frame(width: cell * 2.3, height: cell * 2.3)
                .scaleEffect(pulse ? 1.12 : 0.82)
                .opacity(pulse ? 0.15 : 0.85)
            Text("🤝").font(.system(size: cell * 0.85))
        }
        .onAppear {
            withAnimation(.easeInOut(duration: 1.0).repeatForever(autoreverses: true)) { pulse = true }
        }
    }
}

/// 지뢰를 밟았을 때의 폭발 연출(보물찾기와 동일한 결).
private struct TouchBlast: View {
    let cell: CGFloat
    @State private var go = false

    var body: some View {
        ZStack {
            Circle()
                .stroke(Color.orange.opacity(0.9), lineWidth: go ? 1.5 : 7)
                .frame(width: cell * 2.6, height: cell * 2.6)
                .scaleEffect(go ? 1.0 : 0.25)
                .opacity(go ? 0 : 0.9)
            Circle()
                .fill(RadialGradient(
                    colors: [.white, .yellow, .orange, .red.opacity(0)],
                    center: .center, startRadius: 0, endRadius: cell * 1.1))
                .frame(width: cell * 2.0, height: cell * 2.0)
                .scaleEffect(go ? 1.2 : 0.2)
                .opacity(go ? 0 : 1)
            Text("💥")
                .font(.system(size: cell * 1.1))
                .scaleEffect(go ? 1.5 : 0.4)
                .opacity(go ? 0 : 1)
        }
        .onAppear { withAnimation(.easeOut(duration: 0.5)) { go = true } }
    }
}

/// 좌우로 잠깐 흔들리는 효과(지뢰 밟을 때).
private struct TouchShake: GeometryEffect {
    var travel: CGFloat = 7
    var shakesPerUnit: CGFloat = 3
    var animatableData: CGFloat

    func effectValue(size: CGSize) -> ProjectionTransform {
        ProjectionTransform(CGAffineTransform(
            translationX: travel * sin(animatableData * .pi * shakesPerUnit), y: 0))
    }
}
