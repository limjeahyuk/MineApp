import SwiftUI

/// 보물찾기 보드 렌더링 — 솔로/멀티 공용.
/// 탭 가능한 셀 그리드(LazyVGrid) + 프런티어 금색 테두리 + 지뢰 폭발 효과 + 밟을 때 보드 흔들림.
///
/// `flipped`(멀티 게스트)면 화면을 180° 뒤집어 그린다 → 양쪽 모두 "내 출발점은 좌상단,
/// 상대는 반대편 먼 모서리에서 다가온다"는 동일한 경험을 갖게 되고, 스크롤 보정이 필요 없다.
struct TreasureBoardView: View {
    @ObservedObject var game: TreasureModel
    let flagMode: Bool
    var flipped: Bool = false
    /// 자동깃발 발동 대기 — 켜지면 셀 탭이 onProbe로 간다(모델 좌표).
    var probeMode: Bool = false
    var onProbe: ((Int, Int) -> Void)? = nil
    /// 복기 모드 — 게임이 끝난 뒤 보드를 보여줄 때 켜진다(가운데 💎로 이동).
    var reviewing: Bool = false

    @State private var shakeAmount: CGFloat = 0   // 지뢰 밟을 때 보드 흔들기

    private let cell: CGFloat = 30
    private let gold = Color(red: 0.95, green: 0.78, blue: 0.30)
    private let oppColor = Color(red: 0.95, green: 0.45, blue: 0.30)   // 상대가 연 칸(공유 보드)

    private var columns: [GridItem] {
        Array(repeating: GridItem(.fixed(cell), spacing: 1), count: game.size)
    }

    /// 화면 좌표 ↔ 모델 좌표 변환(뒤집힘이면 중심 대칭). 두 번 적용하면 원래대로(대합 함수).
    private func flip(_ r: Int, _ c: Int) -> (Int, Int) {
        flipped ? (game.size - 1 - r, game.size - 1 - c) : (r, c)
    }

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView([.horizontal, .vertical], showsIndicators: true) {
                LazyVGrid(columns: columns, spacing: 1) {
                    ForEach(0..<(game.size * game.size), id: \.self) { idx in
                        cellView(idx / game.size, idx % game.size).id(idx)   // 화면 좌표
                    }
                }
                .padding(3)
                // 폭발 효과 — 보드 콘텐츠 위에 올려 스크롤과 함께 움직이게 한다.
                .overlay(alignment: .topLeading) {
                    ForEach(game.blasts) { b in
                        let (dr, dc) = flip(b.r, b.c)
                        TreasureBlast(cell: cell)
                            .position(blastCenter(dr, dc))
                            .allowsHitTesting(false)
                    }
                }
            }
            .background(RoundedRectangle(cornerRadius: 12).fill(Theme.boardFrame))
            .clipShape(RoundedRectangle(cornerRadius: 12))
            .modifier(ShakeEffect(animatableData: shakeAmount))
            // 지뢰를 밟을 때마다 보드를 잠깐 흔든다(터지는 충격감).
            .onChange(of: game.minesHit) { _, _ in
                withAnimation(.linear(duration: 0.4)) { shakeAmount += 1 }
            }
            // 복기 진입 시 가운데 보물(💎)이 화면 중앙에 오도록 이동한다.
            // 중앙 칸은 뒤집어도 중앙이라(홀수 보드) 화면 좌표로 그대로 쓴다.
            .onChange(of: reviewing) { _, on in
                guard on else { return }
                let idx = game.center * game.size + game.center
                for delay in [0.0, 0.2, 0.45, 0.8] {
                    DispatchQueue.main.asyncAfter(deadline: .now() + delay) {
                        withAnimation(.easeInOut(duration: 0.4)) { proxy.scrollTo(idx, anchor: .center) }
                    }
                }
            }
        }
    }

    /// 화면 셀 (dr,dc) 중심의 보드 콘텐츠 좌표(셀 30 + 간격 1 + 바깥 패딩 3 기준).
    private func blastCenter(_ dr: Int, _ dc: Int) -> CGPoint {
        let step = cell + 1
        return CGPoint(x: 3 + CGFloat(dc) * step + cell / 2,
                       y: 3 + CGFloat(dr) * step + cell / 2)
    }

    @ViewBuilder
    private func cellView(_ dr: Int, _ dc: Int) -> some View {
        let (r, c) = flip(dr, dc)               // 화면 → 모델
        let d = game.grid[r][c]
        let frontier = !d.isRevealed && game.isFrontier(r, c)
        ZStack {
            RoundedRectangle(cornerRadius: 3)
                .fill(fillColor(d))
                .overlay(
                    RoundedRectangle(cornerRadius: 3)
                        .stroke(frontier ? gold.opacity(0.9) : Color.clear,
                                lineWidth: frontier ? 1.6 : 0)
                )
            cellLabel(d)
        }
        .frame(width: cell, height: cell)
        .contentShape(Rectangle())
        .onTapGesture {
            if probeMode {
                onProbe?(r, c)                   // 자동깃발 발동: 탭한 숫자칸 주변 지뢰에 깃발
            } else if game.grid[r][c].isRevealed {
                game.chord(r, c)                 // 열린 숫자 탭 = 주변 일괄 열기(모드 무관)
            } else if flagMode {
                game.toggleFlag(r, c)            // 깃발 모드: 닫힌 칸 탭 = 깃발
            } else {
                game.tap(r, c)                   // 일반 모드: 닫힌 칸 탭 = 열기
            }
        }
        .onLongPressGesture(minimumDuration: 0.25) {
            guard !probeMode, !game.grid[r][c].isRevealed else { return }
            if flagMode { game.tap(r, c) }       // 깃발 모드: 길게 = 열기
            else { game.toggleFlag(r, c) }       // 일반 모드: 길게 = 깃발
        }
    }

    private func fillColor(_ d: TreasureModel.TCell) -> Color {
        if d.isRevealed {
            if d.isTreasure { return gold.opacity(0.32) }
            if d.exploded { return Color.red.opacity(0.30) }
            // 상대가 연 칸은 상대 색으로 → "상대가 어디까지 왔는지" 한눈에 보인다.
            return d.owner == .opponent ? oppColor.opacity(0.30) : Theme.cellRevealed
        }
        // 닫힌 보물 칸도 옅은 금색으로 → 가운데 3×3 목표 영역이 보인다.
        return d.isTreasure ? gold.opacity(0.18) : Theme.cellClosedTop
    }

    @ViewBuilder
    private func cellLabel(_ d: TreasureModel.TCell) -> some View {
        if d.isRevealed {
            if d.isTreasure {
                Text("💎").font(.system(size: cell * 0.6))
            } else if d.exploded {
                Text("💣").font(.system(size: cell * 0.5))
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
                Text("🚩").font(.system(size: cell * 0.5))
            }
        } else if game.won && d.isMine {
            Text("💣").font(.system(size: cell * 0.5))
        } else if d.isTreasure {
            Text("💎").font(.system(size: cell * 0.5)).opacity(0.5)
        }
    }

    /// CellView/튜토리얼과 동일한 숫자 색(라이트/다크 적응형).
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

/// 지뢰를 밟았을 때의 폭발 연출 — 나타나며 커지고 사라진다(충격파 링 + 불꽃 코어 + 💥).
private struct TreasureBlast: View {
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

/// 좌우로 잠깐 흔들리는 효과 — animatableData를 0→1로 올리면 정수에서 제자리로 돌아온다.
private struct ShakeEffect: GeometryEffect {
    var travel: CGFloat = 7
    var shakesPerUnit: CGFloat = 3
    var animatableData: CGFloat

    func effectValue(size: CGSize) -> ProjectionTransform {
        ProjectionTransform(CGAffineTransform(
            translationX: travel * sin(animatableData * .pi * shakesPerUnit), y: 0))
    }
}
