import SwiftUI

// MARK: - 튜토리얼 데이터 모델

/// 미니보드 한 칸의 종류 (튜토리얼 일러스트 전용 — 실제 게임 셀과 별개).
enum TutoCell: Equatable {
    case hidden            // 닫힌 칸(아직 모름)
    case empty             // 열린 빈 칸(주변 지뢰 0)
    case number(Int)       // 열린 숫자 칸
    case flag              // 깃발(지뢰로 확정 표시)
    case mine              // 결론: 여기는 지뢰 (빨강 강조)
    case safe              // 결론: 여기는 안전 (초록 강조)
    case wall              // 보드 밖(벽) — 빈 공간
}

/// 튜토리얼 한 과 — 제목·설명·미니보드·결론.
struct TutoLesson: Identifiable {
    let id = UUID()
    let badge: String       // 좌상단 배지(숫자/이모지)
    let title: String
    let detail: String      // 상황 설명
    let board: [[TutoCell]] // 미니보드
    let conclusion: String  // 핵심 결론(한 줄)
}

// MARK: - 튜토리얼 콘텐츠

enum TutorialContent {
    /// 자주 쓰는 지뢰찾기 공식 모음.
    static let lessons: [TutoLesson] = [
        // 1. 기본 규칙
        TutoLesson(
            badge: "①",
            title: "숫자의 의미",
            detail: "열린 숫자는 그 칸과 맞닿은 8칸 안에 있는 지뢰의 개수예요. "
                  + "아래 '2'는 주변 닫힌 칸 중 정확히 2개가 지뢰라는 뜻이에요.",
            board: [
                [.hidden, .hidden, .hidden],
                [.hidden, .number(2), .hidden],
                [.empty,  .empty,    .empty],
            ],
            conclusion: "숫자 = 인접한 8칸 속 지뢰 수"
        ),

        // 2. 숫자 = 닫힌 칸 수 → 모두 지뢰
        TutoLesson(
            badge: "②",
            title: "전부 지뢰일 때",
            detail: "숫자와 맞닿은 '닫힌 칸 수'가 그 숫자와 같다면, 그 닫힌 칸은 모두 지뢰예요. "
                  + "여기 '3'에 닫힌 칸이 딱 3개뿐이라, 셋 다 지뢰로 확정돼요.",
            board: [
                [.mine,  .mine,     .mine],
                [.empty, .number(3), .empty],
                [.empty, .empty,    .empty],
            ],
            conclusion: "닫힌 칸 수 = 숫자 → 전부 지뢰(깃발)"
        ),

        // 3. 숫자 = 깃발 수 → 나머지 안전 (chord)
        TutoLesson(
            badge: "③",
            title: "전부 안전할 때",
            detail: "이미 꽂은 깃발 수가 숫자와 같다면, 그 숫자 주변의 남은 닫힌 칸은 모두 안전해요. "
                  + "'1' 옆 깃발이 1개라 나머지 칸은 안심하고 열 수 있어요.",
            board: [
                [.flag,  .safe,     .safe],
                [.empty, .number(1), .safe],
                [.empty, .empty,    .safe],
            ],
            conclusion: "깃발 수 = 숫자 → 나머지는 모두 안전"
        ),

        // 4. 1-2-1 패턴
        TutoLesson(
            badge: "1·2·1",
            title: "1-2-1 패턴",
            detail: "한 줄로 1-2-1이 나오고 한쪽이 트여 있으면, 양쪽 1 끝의 칸이 지뢰, "
                  + "가운데 2 위의 칸은 안전이에요. 가장 자주 나오는 공식이에요.",
            board: [
                [.mine,      .safe,      .mine],
                [.number(1), .number(2), .number(1)],
                [.empty,     .empty,     .empty],
            ],
            conclusion: "양 끝(1) = 지뢰, 가운데(2) = 안전"
        ),

        // 5. 1-2-2-1 패턴
        TutoLesson(
            badge: "1·2·2·1",
            title: "1-2-2-1 패턴",
            detail: "1-2-2-1이 한 줄로 늘어서면 가운데 두 칸(2 위)이 지뢰, "
                  + "양 끝(1 위)이 안전이에요. 1-2-1과 짝꿍처럼 외워두면 좋아요.",
            board: [
                [.safe,      .mine,      .mine,      .safe],
                [.number(1), .number(2), .number(2), .number(1)],
                [.empty,     .empty,     .empty,     .empty],
            ],
            conclusion: "가운데 둘(2·2) = 지뢰, 양 끝(1·1) = 안전"
        ),

        // 6. 1-1 부분집합 패턴
        TutoLesson(
            badge: "1·1",
            title: "1-1 패턴",
            detail: "벽을 따라 1-1이 이어질 때, 왼쪽 1이 보는 칸이 오른쪽 1이 보는 칸에 포함되면 "
                  + "그 바깥쪽 칸은 안전해요. 지뢰 위치는 아직 몰라도 안전칸부터 열 수 있어요.",
            board: [
                [.hidden,    .hidden,    .safe],
                [.number(1), .number(1), .empty],
                [.wall,      .wall,      .empty],
            ],
            conclusion: "겹치는 칸 바깥(▢)은 안전 — 먼저 열기"
        ),
    ]
}

// MARK: - 미니보드 렌더러

/// 튜토리얼 일러스트용 정적 미니보드.
private struct TutoBoardView: View {
    let board: [[TutoCell]]
    var cell: CGFloat = 38
    private let spacing: CGFloat = 4

    var body: some View {
        VStack(spacing: spacing) {
            ForEach(Array(board.enumerated()), id: \.offset) { _, row in
                HStack(spacing: spacing) {
                    ForEach(Array(row.enumerated()), id: \.offset) { _, c in
                        TutoCellView(cell: c, size: cell)
                    }
                }
            }
        }
    }
}

private struct TutoCellView: View {
    let cell: TutoCell
    let size: CGFloat

    private let mineRed = Color(red: 0.92, green: 0.34, blue: 0.34)
    private let safeGreen = Color(red: 0.30, green: 0.78, blue: 0.48)

    var body: some View {
        ZStack {
            background
            content
        }
        .frame(width: size, height: size)
    }

    @ViewBuilder
    private var background: some View {
        switch cell {
        case .wall:
            Color.clear
        case .empty, .number:
            RoundedRectangle(cornerRadius: 3)
                .fill(Color(white: 0.13))
                .overlay(RoundedRectangle(cornerRadius: 3).stroke(Color(white: 0.22), lineWidth: 0.5))
        case .mine:
            RoundedRectangle(cornerRadius: 4)
                .fill(mineRed.opacity(0.22))
                .overlay(RoundedRectangle(cornerRadius: 4).stroke(mineRed, lineWidth: 1.5))
        case .safe:
            RoundedRectangle(cornerRadius: 4)
                .fill(safeGreen.opacity(0.22))
                .overlay(RoundedRectangle(cornerRadius: 4).stroke(safeGreen, lineWidth: 1.5))
        case .hidden, .flag:
            RoundedRectangle(cornerRadius: 3)
                .fill(LinearGradient(colors: [Color(white: 0.34), Color(white: 0.22)],
                                     startPoint: .topLeading, endPoint: .bottomTrailing))
                .overlay(RoundedRectangle(cornerRadius: 3).stroke(Color(white: 0.45), lineWidth: 0.5))
        }
    }

    @ViewBuilder
    private var content: some View {
        switch cell {
        case .number(let n):
            Text("\(n)")
                .font(.system(size: size * 0.55, weight: .heavy, design: .rounded))
                .foregroundColor(numberColor(n))
        case .flag:
            Text("🚩").font(.system(size: size * 0.46))
        case .mine:
            Text("💣").font(.system(size: size * 0.46))
        case .safe:
            Image(systemName: "checkmark")
                .font(.system(size: size * 0.4, weight: .black))
                .foregroundColor(safeGreen)
        case .empty, .hidden, .wall:
            EmptyView()
        }
    }

    /// CellView의 숫자 색과 동일하게 맞춤.
    private func numberColor(_ n: Int) -> Color {
        switch n {
        case 1: return Color(red: 0.40, green: 0.70, blue: 1.00)
        case 2: return Color(red: 0.40, green: 0.85, blue: 0.45)
        case 3: return Color(red: 1.00, green: 0.45, blue: 0.45)
        case 4: return Color(red: 0.70, green: 0.58, blue: 1.00)
        case 5: return Color(red: 1.00, green: 0.72, blue: 0.32)
        case 6: return Color(red: 0.35, green: 0.85, blue: 0.85)
        case 7: return Color(white: 0.92)
        default: return Color(white: 0.62)
        }
    }
}

// MARK: - 튜토리얼 화면

/// 지뢰찾기 공식(패턴) 튜토리얼 — 상황 일러스트 + 설명.
struct TutorialView: View {
    let onClose: () -> Void

    private let sheetBackground = Color(red: 0.10, green: 0.11, blue: 0.13)
    private let mineRed = Color(red: 0.92, green: 0.34, blue: 0.34)
    private let safeGreen = Color(red: 0.30, green: 0.78, blue: 0.48)

    var body: some View {
        NavigationStack {
            ScrollView(showsIndicators: false) {
                VStack(spacing: 16) {
                    intro
                    legend
                    ForEach(TutorialContent.lessons) { lesson in
                        lessonCard(lesson)
                    }
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 18)
                .padding(.top, 14)
                .padding(.bottom, 28)
            }
            .frame(maxWidth: .infinity)
            .background(sheetBackground.ignoresSafeArea())
            .navigationTitle("공략 튜토리얼")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("닫기") { onClose() }
                }
            }
        }
        .preferredColorScheme(.dark)
    }

    private var intro: some View {
        VStack(spacing: 6) {
            Text("🧠 지뢰찾기 공식")
                .font(.system(size: 18, weight: .heavy, design: .rounded))
                .foregroundColor(.white)
            Text("자주 나오는 패턴을 익히면 찍지 않고도 풀 수 있어요.")
                .font(.system(size: 13))
                .foregroundColor(Color(white: 0.55))
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 4)
    }

    /// 색 의미 안내 (지뢰=빨강, 안전=초록)
    private var legend: some View {
        HStack(spacing: 16) {
            legendItem(color: mineRed, icon: "💣", text: "지뢰 확정")
            legendItem(color: safeGreen, icon: "✓", text: "안전 확정")
        }
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity)
        .background(RoundedRectangle(cornerRadius: 12).fill(Color(white: 0.14)))
    }

    private func legendItem(color: Color, icon: String, text: String) -> some View {
        HStack(spacing: 7) {
            RoundedRectangle(cornerRadius: 4)
                .fill(color.opacity(0.22))
                .overlay(RoundedRectangle(cornerRadius: 4).stroke(color, lineWidth: 1.5))
                .frame(width: 18, height: 18)
            Text(text)
                .font(.system(size: 12, weight: .semibold))
                .foregroundColor(Color(white: 0.8))
        }
    }

    private func lessonCard(_ lesson: TutoLesson) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                Text(lesson.badge)
                    .font(.system(size: 13, weight: .heavy, design: .rounded))
                    .foregroundColor(.black)
                    .padding(.horizontal, 9).padding(.vertical, 5)
                    .background(Capsule().fill(Color(red: 0.95, green: 0.78, blue: 0.30)))
                Text(lesson.title)
                    .font(.system(size: 17, weight: .bold))
                    .foregroundColor(.white)
            }

            Text(lesson.detail)
                .font(.system(size: 13))
                .foregroundColor(Color(white: 0.62))
                .fixedSize(horizontal: false, vertical: true)

            TutoBoardView(board: lesson.board)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 6)

            HStack(spacing: 7) {
                Image(systemName: "lightbulb.fill")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundColor(Color(red: 0.95, green: 0.78, blue: 0.30))
                Text(lesson.conclusion)
                    .font(.system(size: 13, weight: .bold))
                    .foregroundColor(.white)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.horizontal, 12).padding(.vertical, 10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 10).fill(Color(white: 0.10)))
        }
        .padding(16)
        .frame(maxWidth: .infinity)
        .background(RoundedRectangle(cornerRadius: 16).fill(Color(white: 0.15)))
    }
}

#Preview {
    TutorialView(onClose: {})
}
