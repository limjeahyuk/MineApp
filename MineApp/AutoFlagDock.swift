import SwiftUI

/// 자동깃발(아이템) 도크 — 솔로·대전·협동 공용.
/// - 초급·중급: 화면 우측 하단에 떠 있는 버튼(아래 빈 공간).
/// - 고급·최고급: 오른쪽 가장자리 탭(서랍 `<`). 손잡이를 눌러 열고, 위아래로 드래그해 위치를 옮긴다.
/// `probing`이 켜지면 호출부(BoardView)가 보드 탭을 자동깃발(onProbe)로 보낸다.
struct AutoFlagDock: View {
    let tickets: Int
    let isPlaying: Bool
    let difficulty: Difficulty
    @Binding var probing: Bool
    /// 엣지 서랍을 쓰는 큰 보드에서 바닥으로부터 띄울 높이(가로/세로에 따라 호출부가 조절).
    var drawerBottomPadding: CGFloat = 96

    @State private var drawerOpen = false
    @State private var drawerOffsetY: CGFloat = 0       // 손잡이 세로 위치(드래그로 이동, 0=가운데)
    @GestureState private var drawerDrag: CGFloat = 0   // 드래그 중 실시간 이동량

    private let itemAccent = Color(red: 0.58, green: 0.42, blue: 0.96)   // 자동깃발 보라

    /// 고급·최고급은 칸이 많아 화면이 빽빽하므로 아이템을 엣지 서랍에 숨긴다.
    private var usesEdgeDrawer: Bool { difficulty == .expert || difficulty == .ultimate }
    private var disabled: Bool { tickets <= 0 || !isPlaying }

    var body: some View {
        if usesEdgeDrawer {
            edgeDrawer.padding(.bottom, drawerBottomPadding)
        } else {
            bottomFloatingItem
        }
    }

    /// 아이템 버튼/손잡이 탭 — 티켓이 있으면 발동 대기(probing)를 켜고 서랍은 닫는다. 다시 누르면 취소.
    private func toggleProbing() {
        Haptics.tap()
        if probing { probing = false; return }
        guard tickets > 0, isPlaying else { return }
        probing = true
        drawerOpen = false
    }

    /// 아이템 버튼(공유 비주얼) — 깃발 아이콘 + 남은 개수. 발동 중엔 강조 표시.
    @ViewBuilder
    private func itemButton(dense: Bool) -> some View {
        Button {
            toggleProbing()
        } label: {
            HStack(spacing: dense ? 6 : 8) {
                Image(systemName: "flag.fill")
                    .font(.system(size: dense ? 16 : 18, weight: .bold))
                VStack(alignment: .leading, spacing: 1) {
                    Text("자동깃발")
                        .font(.system(size: dense ? 11 : 13, weight: .bold))
                    Text(probing ? "숫자칸 선택" : "남은 \(tickets)개")
                        .font(.system(size: dense ? 9 : 11, weight: .medium))
                        .opacity(0.85)
                }
            }
            .foregroundColor(probing ? .white : (disabled ? Theme.textTertiary : Theme.text))
            .padding(.horizontal, dense ? 12 : 16)
            .padding(.vertical, dense ? 8 : 11)
            .background(
                Capsule()
                    .fill(probing ? itemAccent : Theme.fill)
                    .overlay(Capsule().stroke(
                        probing ? Color.white.opacity(0.85)
                                : itemAccent.opacity(disabled ? 0.0 : 0.55),
                        lineWidth: probing ? 2 : 1.5))
            )
            .shadow(color: probing ? itemAccent.opacity(0.6) : .clear, radius: 8)
        }
        .buttonStyle(.plain)
        .disabled(disabled && !probing)
        .animation(.easeInOut(duration: 0.15), value: probing)
        .animation(.easeInOut(duration: 0.15), value: tickets)
    }

    /// 초급·중급: 화면 우측 하단에 떠 있는 아이템 버튼.
    private var bottomFloatingItem: some View {
        itemButton(dense: false)
            .padding(.trailing, 14)
            .padding(.bottom, 52)
    }

    /// 고급·최고급: 오른쪽 가장자리 탭(서랍). 탭을 누르면 아이템이 슬라이드로 나오고, 아이템을 눌러 발동한다.
    private var edgeDrawer: some View {
        HStack(spacing: 0) {
            if drawerOpen {
                itemButton(dense: true)
                    .padding(8)
                    .background(
                        RoundedRectangle(cornerRadius: 16)
                            .fill(Theme.surface)
                            .overlay(RoundedRectangle(cornerRadius: 16).stroke(Theme.border, lineWidth: 1))
                            .shadow(color: .black.opacity(0.25), radius: 8, x: -2, y: 2)
                    )
                    .padding(.trailing, 2)
                    .transition(.move(edge: .trailing).combined(with: .opacity))
            }
            // 가장자리 손잡이 — 발동 중이면 취소, 아니면 서랍 열고닫기
            Button {
                Haptics.tap()
                if probing { probing = false } else { drawerOpen.toggle() }
            } label: {
                VStack(spacing: 3) {
                    Image(systemName: drawerHandleIcon)
                        .font(.system(size: 12, weight: .black))
                    if !probing && tickets > 0 {
                        Text("\(tickets)")
                            .font(.system(size: 10, weight: .heavy, design: .rounded))
                    }
                }
                .foregroundColor(.white)
                .frame(width: 18, height: 84)
                .background(
                    UnevenRoundedRectangle(topLeadingRadius: 12, bottomLeadingRadius: 12)
                        .fill(probing ? itemAccent : itemAccent.opacity(0.9))
                        .shadow(color: .black.opacity(0.35), radius: 4, x: -2, y: 0)
                )
            }
            .buttonStyle(.plain)
        }
        .offset(y: drawerOffsetY + drawerDrag)
        // 손잡이를 위아래로 드래그해 위치 이동 (탭은 그대로 열고닫기로 동작)
        .simultaneousGesture(
            DragGesture(minimumDistance: 8)
                .updating($drawerDrag) { value, state, _ in
                    state = value.translation.height
                }
                .onEnded { value in
                    let limit = UIScreen.main.bounds.height / 2 - 110
                    drawerOffsetY = min(max(drawerOffsetY + value.translation.height, -limit), limit)
                }
        )
        .animation(.easeInOut(duration: 0.2), value: drawerOpen)
        .animation(.easeInOut(duration: 0.15), value: probing)
    }

    private var drawerHandleIcon: String {
        if probing { return "xmark" }                       // 발동 중 → 취소
        return drawerOpen ? "chevron.right" : "chevron.left"
    }
}
