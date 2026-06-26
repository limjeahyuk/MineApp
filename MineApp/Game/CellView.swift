import SwiftUI

struct CellView: View {
    let cell: Cell
    let gameEnded: Bool
    let flagMode: Bool
    let cellSize: CGSize
    let onReveal: () -> Void
    let onFlag: () -> Void
    /// 자동깃발 발동 대기 상태 — 켜지면 어떤 탭이든 이 칸을 '발동'(onProbe)으로 보낸다.
    var probeMode: Bool = false
    var onProbe: () -> Void = {}

    /// 글자/이모지 크기는 셀의 짧은 변 기준으로 스케일
    private var unit: CGFloat { min(cellSize.width, cellSize.height) }

    /// 황금지뢰 깃발 색(금색).
    private let goldFlag = Color(red: 0.95, green: 0.74, blue: 0.18)

    var body: some View {
        ZStack {
            background
            content
        }
        .frame(width: cellSize.width, height: cellSize.height)
        .contentShape(Rectangle())
        // 일반 모드 → 탭: 칸 열기 / 길게: 깃발
        // 깃발 모드 → 탭: 깃발 / 길게: 칸 열기  (헤더의 깃발 버튼으로 전환)
        .onTapGesture {
            if probeMode { onProbe(); return }   // 자동깃발: 탭한 숫자칸 주변 지뢰에 깃발
            if flagMode {
                // 깃발 모드: 닫힌 칸은 깃발 / 열린 숫자는 주변 일괄 열기(chord)
                if cell.isRevealed { onReveal() } else { flagAction() }
            } else {
                onReveal()
            }
        }
        .onLongPressGesture(minimumDuration: 0.3) {
            if probeMode { onProbe(); return }
            if flagMode { onReveal() } else { flagAction() }
        }
    }

    private func flagAction() {
        Haptics.flagTap()
        onFlag()
    }

    @ViewBuilder
    private var background: some View {
        if cell.isRevealed {
            // 열린 칸: 평평하게 (가라앉은 느낌)
            RoundedRectangle(cornerRadius: 2)
                .fill(cell.exploded ? Theme.cellExploded : Theme.cellRevealed)
                .overlay(
                    RoundedRectangle(cornerRadius: 2)
                        .stroke(Theme.cellRevealedStroke, lineWidth: 0.5)
                )
        } else {
            // 닫힌 칸: 살짝 밝은 그라데이션 (도드라진 느낌)
            RoundedRectangle(cornerRadius: 3)
                .fill(
                    LinearGradient(
                        colors: [Theme.cellClosedTop, Theme.cellClosedBottom],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 3)
                        .stroke(Theme.cellClosedStroke, lineWidth: 0.5)
                )
        }
    }

    @ViewBuilder
    private var content: some View {
        if cell.isFlagged && !cell.isRevealed {
            // 게임이 끝났는데 지뢰가 아닌 곳에 깃발이면 오답 표시
            if gameEnded && !cell.isMine {
                Text("❌").font(.system(size: unit * 0.5))
            } else if let owner = cell.flagOwner {
                // 지뢰 대결(공유 보드): 누가 꽂았는지 색으로 구분
                Image(systemName: "flag.fill")
                    .font(.system(size: unit * 0.5, weight: .black))
                    .foregroundColor(flagColor(owner))
            } else if cell.isGolden {
                // 황금지뢰를 깃발로 발견 — 금색 깃발로 '보물' 느낌을 준다
                Image(systemName: "flag.fill")
                    .font(.system(size: unit * 0.5, weight: .black))
                    .foregroundColor(goldFlag)
                    .shadow(color: goldFlag.opacity(0.7), radius: unit * 0.06)
            } else {
                Text("🚩").font(.system(size: unit * 0.5))
            }
        } else if cell.isRevealed {
            if cell.isMine {
                // 황금지뢰가 게임오버로 드러나면 보물(💰)로 구분된다.
                Text(cell.isGolden ? "💰" : "💣").font(.system(size: unit * 0.52))
            } else if cell.adjacent > 0 {
                Text("\(cell.adjacent)")
                    .font(.system(size: unit * 0.58, weight: .heavy, design: .rounded))
                    .foregroundColor(numberColor(cell.adjacent))
            }
        }
    }

    /// 깃발 소유자 색 (나=파랑, 상대=주황) — MultiplayerView의 meColor/oppColor와 맞춤
    private func flagColor(_ owner: FlagOwner) -> Color {
        switch owner {
        case .me:       return Color(red: 0.30, green: 0.65, blue: 1.00)
        case .opponent: return Color(red: 0.98, green: 0.50, blue: 0.32)
        }
    }

    /// 숫자 색 — 다크에선 밝게, 라이트에선 클래식 지뢰찾기처럼 진하게.
    private func numberColor(_ n: Int) -> Color {
        switch n {
        case 1: return Theme.rgb(dark: (0.40, 0.70, 1.00), light: (0.10, 0.20, 0.85))   // 파랑
        case 2: return Theme.rgb(dark: (0.40, 0.85, 0.45), light: (0.10, 0.50, 0.12))   // 초록
        case 3: return Theme.rgb(dark: (1.00, 0.45, 0.45), light: (0.80, 0.05, 0.05))   // 빨강
        case 4: return Theme.rgb(dark: (0.70, 0.58, 1.00), light: (0.30, 0.10, 0.55))   // 보라/네이비
        case 5: return Theme.rgb(dark: (1.00, 0.72, 0.32), light: (0.55, 0.20, 0.05))   // 앰버/마룬
        case 6: return Theme.rgb(dark: (0.35, 0.85, 0.85), light: (0.05, 0.45, 0.50))   // 청록
        case 7: return Theme.rgb(dark: (0.92, 0.92, 0.92), light: (0.10, 0.10, 0.10))   // 흰색/검정
        default: return Theme.rgb(dark: (0.62, 0.62, 0.62), light: (0.40, 0.40, 0.40))  // 회색(8)
        }
    }
}
