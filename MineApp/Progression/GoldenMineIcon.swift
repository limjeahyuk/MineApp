import SwiftUI

/// 코드로 그린 '황금 지뢰' 아이콘 — 코인(통화) 표시에 쓴다.
///
/// 금색 그라데이션 구(球) + 바깥으로 뻗는 스파이크 8개 + 좌상단 하이라이트로,
/// 게임 속 황금지뢰(`CellView`의 금색 깃발/💰)와 어울리는 '황금 해군 기뢰' 느낌을 낸다.
/// 이미지 에셋 없이 벡터로 그리므로 어느 크기에서도 또렷하다.
///
/// 모든 도형은 `size`에 비례하며 스파이크 끝까지 `size × size` 사각형 안에 들어온다.
struct GoldenMineIcon: View {
    /// 아이콘 한 변의 길이(pt). 스파이크 끝을 포함한 바깥 사각형 기준.
    var size: CGFloat = 24

    private let highlight = Color(red: 1.00, green: 0.93, blue: 0.58)   // 빛 받는 면
    private let goldMid   = Color(red: 0.96, green: 0.76, blue: 0.24)   // 본체 금색
    private let goldDeep  = Color(red: 0.70, green: 0.46, blue: 0.06)   // 그늘/외곽

    var body: some View {
        ZStack {
            // 스파이크 8개 — 구 뒤에서 45°씩 바깥으로 뻗는다(끝은 둥근 뿔).
            ForEach(0..<8, id: \.self) { i in
                Capsule()
                    .fill(LinearGradient(colors: [goldMid, goldDeep],
                                         startPoint: .top, endPoint: .bottom))
                    .frame(width: size * 0.11, height: size * 0.26)
                    .offset(y: -size * 0.36)
                    .rotationEffect(.degrees(Double(i) * 45))
            }
            // 본체 구 — 좌상단에서 빛을 받는 금속 금색.
            Circle()
                .fill(RadialGradient(
                    colors: [highlight, goldMid, goldDeep],
                    center: UnitPoint(x: 0.34, y: 0.30),
                    startRadius: 0,
                    endRadius: size * 0.40))
                .frame(width: size * 0.70, height: size * 0.70)
                .overlay(Circle().stroke(goldDeep.opacity(0.55),
                                         lineWidth: max(0.5, size * 0.02)))
            // 반짝임 하이라이트 — 좌상단의 작은 광점.
            Circle()
                .fill(Color.white.opacity(0.7))
                .frame(width: size * 0.15, height: size * 0.15)
                .offset(x: -size * 0.12, y: -size * 0.13)
                .blur(radius: size * 0.015)
        }
        .frame(width: size, height: size)
        .accessibilityLabel(Text("코인"))
    }
}

#Preview {
    HStack(spacing: 18) {
        GoldenMineIcon(size: 18)
        GoldenMineIcon(size: 38)
        GoldenMineIcon(size: 64)
    }
    .padding(40)
    .background(Color.black)
}
