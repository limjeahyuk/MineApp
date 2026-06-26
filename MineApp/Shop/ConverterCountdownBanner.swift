import SwiftUI

/// 변환기 발동 카운트다운 배너 — 보드 위에 잠깐 떠서 "변환기 사용!" → 3 → 2 → 1 → 끝!
///
/// 변환은 발동 후 `GameModel.converterDuration`초 동안 '보드를 탭해 깃발 꽂기'로 진행되므로,
/// 모달 `alert`(보드를 가리고 입력을 막는다)이 아니라 입력을 통과시키는 비모달 오버레이로 띄운다.
/// 게임모델의 변환 활성 플래그(`active`)가 꺼짐→켜짐으로 바뀌는 순간 카운트다운을 시작한다.
struct ConverterCountdownBanner: View {
    /// 호출부의 `converterActive`(@State)를 그대로 넘긴다. false→true 전환을 발동 신호로 본다.
    let active: Bool

    @State private var visible = false
    @State private var label = ""        // "3" → "2" → "1" → "끝!"
    @State private var generation = 0    // 새 발동마다 +1 — 이전 발동의 예약 작업을 무효화

    private let accent = Color(red: 0.20, green: 0.72, blue: 0.55)   // 변환기 에메랄드(도크와 동일)

    var body: some View {
        VStack(spacing: 0) {
            if visible { banner }
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .allowsHitTesting(false)   // 카운트다운 중에도 보드 탭(깃발 꽂기)이 통과해야 변환이 된다
        .onChange(of: active) { _, now in
            if now { start() }
        }
    }

    private var banner: some View {
        HStack(spacing: 14) {
            Image(systemName: "wand.and.stars")
                .font(.system(size: 24, weight: .bold))
            VStack(alignment: .leading, spacing: 2) {
                Text("변환기 사용!")
                    .font(.system(size: 16, weight: .heavy))
                Text("지뢰에 깃발을!")
                    .font(.system(size: 12, weight: .semibold))
                    .opacity(0.9)
            }
            Text(label)
                .font(.system(size: label.count > 1 ? 19 : 28, weight: .heavy, design: .rounded))
                .foregroundColor(accent)
                .monospacedDigit()
                .frame(width: 46, height: 46)
                .background(Circle().fill(.white))
                .contentTransition(.numericText())
        }
        .foregroundColor(.white)
        .padding(.leading, 20)
        .padding(.trailing, 12)
        .padding(.vertical, 12)
        .background(
            Capsule(style: .continuous)
                .fill(accent)
                .shadow(color: accent.opacity(0.45), radius: 12, y: 4)
        )
        .padding(.top, 88)
        .transition(.scale(scale: 0.85).combined(with: .opacity))
    }

    /// 카운트다운 시퀀스: "3"(1초) → "2"(1초) → "1"(1초) → "끝!"(0.7초) → 사라짐.
    /// 변환 활성 시간(`converterDuration`=3초)과 정확히 맞물린다.
    private func start() {
        generation += 1
        let g = generation
        let secs = max(1, Int(GameModel.converterDuration.rounded()))

        label = "\(secs)"
        withAnimation(.spring(response: 0.32, dampingFraction: 0.7)) { visible = true }

        for i in 1...secs {
            DispatchQueue.main.asyncAfter(deadline: .now() + Double(i)) {
                guard g == generation else { return }
                let left = secs - i
                withAnimation(.easeInOut(duration: 0.2)) {
                    label = left > 0 ? "\(left)" : "끝!"
                }
            }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + Double(secs) + 0.7) {
            guard g == generation else { return }
            withAnimation(.easeInOut(duration: 0.3)) { visible = false }
        }
    }
}
