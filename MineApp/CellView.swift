import SwiftUI

struct CellView: View {
    let cell: Cell
    let gameEnded: Bool
    let flagMode: Bool
    let cellSize: CGSize
    let onReveal: () -> Void
    let onFlag: () -> Void

    /// 글자/이모지 크기는 셀의 짧은 변 기준으로 스케일
    private var unit: CGFloat { min(cellSize.width, cellSize.height) }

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
            if flagMode {
                // 깃발 모드: 닫힌 칸은 깃발 / 열린 숫자는 주변 일괄 열기(chord)
                if cell.isRevealed { onReveal() } else { flagAction() }
            } else {
                onReveal()
            }
        }
        .onLongPressGesture(minimumDuration: 0.3) {
            if flagMode { onReveal() } else { flagAction() }
        }
    }

    private func flagAction() {
        Haptics.tap()
        onFlag()
    }

    @ViewBuilder
    private var background: some View {
        if cell.isRevealed {
            // 열린 칸: 어둡고 평평하게 (가라앉은 느낌)
            RoundedRectangle(cornerRadius: 2)
                .fill(cell.exploded ? Color(red: 0.55, green: 0.12, blue: 0.12)
                                    : Color(white: 0.13))
                .overlay(
                    RoundedRectangle(cornerRadius: 2)
                        .stroke(Color(white: 0.22), lineWidth: 0.5)
                )
        } else {
            // 닫힌 칸: 살짝 밝은 그라데이션 (도드라진 느낌)
            RoundedRectangle(cornerRadius: 3)
                .fill(
                    LinearGradient(
                        colors: [Color(white: 0.34), Color(white: 0.22)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 3)
                        .stroke(Color(white: 0.45), lineWidth: 0.5)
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
            } else {
                Text("🚩").font(.system(size: unit * 0.5))
            }
        } else if cell.isRevealed {
            if cell.isMine {
                Text("💣").font(.system(size: unit * 0.52))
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

    /// 다크 배경에서도 잘 보이도록 밝게 조정한 숫자 색
    private func numberColor(_ n: Int) -> Color {
        switch n {
        case 1: return Color(red: 0.40, green: 0.70, blue: 1.00)   // 밝은 파랑
        case 2: return Color(red: 0.40, green: 0.85, blue: 0.45)   // 초록
        case 3: return Color(red: 1.00, green: 0.45, blue: 0.45)   // 코랄 레드
        case 4: return Color(red: 0.70, green: 0.58, blue: 1.00)   // 보라
        case 5: return Color(red: 1.00, green: 0.72, blue: 0.32)   // 앰버
        case 6: return Color(red: 0.35, green: 0.85, blue: 0.85)   // 청록
        case 7: return Color(white: 0.92)                          // 거의 흰색
        default: return Color(white: 0.62)                         // 회색(8)
        }
    }
}
