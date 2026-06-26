import SwiftUI

/// 자동깃발(아이템) 도크 — 솔로·대전·협동 공용.
/// - 초급·중급: 화면 우측 하단에 떠 있는 버튼(아래 빈 공간).
/// - 고급·최고급: 오른쪽 가장자리 탭(서랍 `<`). 손잡이를 눌러 열고, 위아래로 드래그해 위치를 옮긴다.
/// `probing`이 켜지면 호출부(BoardView)가 보드 탭을 자동깃발(onProbe)로 보낸다.
struct AutoFlagDock: View {
    let tickets: Int
    let isPlaying: Bool
    /// 칸이 많아 화면이 빽빽한 큰 보드는 아이템을 오른쪽 엣지 서랍에 숨긴다(고급·최고급·보물찾기).
    let usesEdgeDrawer: Bool
    @Binding var probing: Bool
    /// 엣지 서랍을 쓰는 큰 보드에서 바닥으로부터 띄울 높이(가로/세로에 따라 호출부가 조절).
    var drawerBottomPadding: CGFloat = 96
    /// 확성기 아이템(‘너에게 닿기를’ 전용) 남은 수 — nil이면 확성기 항목 없음(자동깃발만 표시).
    /// 값이 있으면 같은 우측 엣지 서랍 안에 확성기 버튼을 함께 넣는다.
    var megaphoneTickets: Int? = nil
    /// 확성기 버튼을 눌렀을 때 — 내 위치를 파트너에게 핑(호출부가 game.useMegaphone 연결).
    var onMegaphone: (() -> Void)? = nil
    /// 변환기 아이템 남은 수 — nil이면 변환기 항목 없음. 값이 있으면 같은 도크에 변환기 버튼을 함께 넣는다.
    var converterTickets: Int? = nil
    /// 변환기 버튼을 눌렀을 때 — 3초간 변환을 켠다(호출부가 game.useConverter 연결).
    var onConverter: (() -> Void)? = nil
    /// 변환기가 지금 활성(3초 카운트다운 중)인지 — 버튼을 강조 표시한다.
    var converterActive: Bool = false

    @State private var drawerOpen = false
    @State private var drawerOffsetY: CGFloat = 0       // 손잡이 세로 위치(드래그로 이동, 0=가운데)
    @GestureState private var drawerDrag: CGFloat = 0   // 드래그 중 실시간 이동량
    /// 같은 도크에 쌓인 칩들(자동깃발·확성기·변환기)을 가장 넓은 칩 너비로 통일 — 왼쪽 가장자리가 어긋나지 않게.
    @State private var chipWidth: CGFloat? = nil

    private let itemAccent = Color(red: 0.58, green: 0.42, blue: 0.96)   // 자동깃발 보라
    private let megaphoneAccent = Color(red: 0.95, green: 0.78, blue: 0.30)   // 확성기 골드
    private let converterAccent = Color(red: 0.20, green: 0.72, blue: 0.55)   // 변환기 에메랄드

    private var disabled: Bool { tickets <= 0 || !isPlaying }
    private var megaphoneDisabled: Bool { (megaphoneTickets ?? 0) <= 0 || !isPlaying }
    private var converterDisabled: Bool { (converterTickets ?? 0) <= 0 || !isPlaying }
    /// 손잡이 강조색 판단 — 자동깃발·확성기·변환기 중 하나라도 쓸 수 있으면 강조.
    private var anyItemReady: Bool { isPlaying && (tickets > 0 || (megaphoneTickets ?? 0) > 0 || (converterTickets ?? 0) > 0) }

    var body: some View {
        Group {
            if usesEdgeDrawer {
                edgeDrawer.padding(.bottom, drawerBottomPadding)
            } else {
                bottomFloatingItem
            }
        }
        // 칩들의 자연 너비 중 최댓값을 모아 chipWidth로 — 모든 칩이 같은 너비가 되도록 되먹임.
        .onPreferenceChange(ItemChipWidthKey.self) { w in
            if w > 0 { chipWidth = w }
        }
    }

    /// 아이템 버튼/손잡이 탭 — 티켓이 있으면 발동 대기(probing)를 켠다. 서랍은 그대로 열어 둬 연속 사용이 쉽다. 다시 누르면 취소.
    private func toggleProbing() {
        Haptics.tap()
        if probing { probing = false; return }
        guard tickets > 0, isPlaying else { return }
        probing = true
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
                    Text(probing ? "숫자칸 선택"
                                 : (tickets > 0 ? "남은 \(tickets)개" : "상점에서 충전"))
                        .font(.system(size: dense ? 9 : 11, weight: .medium))
                        .opacity(0.85)
                }
            }
            .modifier(EqualChipWidth(width: chipWidth))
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

    /// 확성기 버튼(서랍 안, 자동깃발과 같은 결) — 누르면 즉시 내 위치를 파트너에게 핑한다.
    /// 자동깃발과 달리 발동 대기(probing)가 없어 한 번 탭으로 끝난다. 서랍은 그대로 열어 둔다.
    @ViewBuilder
    private func megaphoneItemButton(dense: Bool) -> some View {
        let count = megaphoneTickets ?? 0
        Button {
            Haptics.tap()
            guard count > 0, isPlaying else { return }
            onMegaphone?()
        } label: {
            HStack(spacing: dense ? 6 : 8) {
                Image(systemName: "megaphone.fill")
                    .font(.system(size: dense ? 16 : 18, weight: .bold))
                VStack(alignment: .leading, spacing: 1) {
                    Text("확성기")
                        .font(.system(size: dense ? 11 : 13, weight: .bold))
                    Text(count > 0 ? "남은 \(count)개" : "상점에서 충전")
                        .font(.system(size: dense ? 9 : 11, weight: .medium))
                        .opacity(0.85)
                }
            }
            .modifier(EqualChipWidth(width: chipWidth))
            .foregroundColor(megaphoneDisabled ? Theme.textTertiary : Theme.text)
            .padding(.horizontal, dense ? 12 : 16)
            .padding(.vertical, dense ? 8 : 11)
            .background(
                Capsule()
                    .fill(Theme.fill)
                    .overlay(Capsule().stroke(
                        megaphoneAccent.opacity(megaphoneDisabled ? 0.0 : 0.55), lineWidth: 1.5))
            )
        }
        .buttonStyle(.plain)
        .disabled(megaphoneDisabled)
        .animation(.easeInOut(duration: 0.15), value: count)
    }

    /// 변환기 버튼(자동깃발/확성기와 같은 결) — 누르면 즉시 3초간 변환을 켠다.
    /// 활성 중(3초)엔 강조 표시하고, 활성 중에는 다시 눌러도 무시(중복 발동 방지).
    @ViewBuilder
    private func converterItemButton(dense: Bool) -> some View {
        let count = converterTickets ?? 0
        Button {
            Haptics.tap()
            guard count > 0, isPlaying, !converterActive else { return }
            onConverter?()
            drawerOpen = false   // 발동하면 서랍을 닫고 카운트다운 배너로 안내한다
        } label: {
            HStack(spacing: dense ? 6 : 8) {
                Image(systemName: "wand.and.stars")
                    .font(.system(size: dense ? 16 : 18, weight: .bold))
                VStack(alignment: .leading, spacing: 1) {
                    Text("변환기")
                        .font(.system(size: dense ? 11 : 13, weight: .bold))
                    Text(count > 0 ? "남은 \(count)개" : "상점에서 충전")
                        .font(.system(size: dense ? 9 : 11, weight: .medium))
                        .opacity(0.85)
                }
            }
            .modifier(EqualChipWidth(width: chipWidth))
            .foregroundColor(converterActive ? .white : (converterDisabled ? Theme.textTertiary : Theme.text))
            .padding(.horizontal, dense ? 12 : 16)
            .padding(.vertical, dense ? 8 : 11)
            .background(
                Capsule()
                    .fill(converterActive ? converterAccent : Theme.fill)
                    .overlay(Capsule().stroke(
                        converterActive ? Color.white.opacity(0.85)
                                        : converterAccent.opacity(converterDisabled ? 0.0 : 0.55),
                        lineWidth: converterActive ? 2 : 1.5))
            )
            .shadow(color: converterActive ? converterAccent.opacity(0.6) : .clear, radius: 8)
        }
        .buttonStyle(.plain)
        .disabled(converterDisabled && !converterActive)
        .animation(.easeInOut(duration: 0.15), value: count)
        .animation(.easeInOut(duration: 0.15), value: converterActive)
    }

    /// 초급·중급: 화면 우측 하단에 떠 있는 아이템 버튼(변환기가 있으면 위에 함께 쌓는다).
    private var bottomFloatingItem: some View {
        VStack(alignment: .trailing, spacing: 8) {
            if converterTickets != nil {
                converterItemButton(dense: false)
            }
            itemButton(dense: false)
        }
        .padding(.trailing, 14)
        .padding(.bottom, 52)
    }

    /// 고급·최고급: 오른쪽 가장자리 탭(서랍). 탭을 누르면 아이템이 슬라이드로 나오고, 아이템을 눌러 발동한다.
    private var edgeDrawer: some View {
        HStack(spacing: 0) {
            if drawerOpen {
                VStack(alignment: .trailing, spacing: 6) {
                    itemButton(dense: true)                       // 자동깃발
                    if megaphoneTickets != nil {
                        megaphoneItemButton(dense: true)          // 확성기(협동 전용) — 같은 서랍에 함께
                    }
                    if converterTickets != nil {
                        converterItemButton(dense: true)          // 변환기 — 같은 서랍에 함께
                    }
                }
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
                // 숫자 대신 색으로 보유 여부 표시 — 쓸 수 있는 아이템이 있으면 보라, 없으면 회색.
                Image(systemName: drawerHandleIcon)
                    .font(.system(size: 13, weight: .black))
                    .foregroundColor(.white)
                    .frame(width: 18, height: 84)
                    .background(
                        UnevenRoundedRectangle(topLeadingRadius: 12, bottomLeadingRadius: 12)
                            .fill(probing ? itemAccent
                                           : (anyItemReady ? itemAccent.opacity(0.9) : Color.gray.opacity(0.55)))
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
        .animation(.easeInOut(duration: 0.15), value: disabled)
        .animation(.easeInOut(duration: 0.15), value: anyItemReady)
    }

    private var drawerHandleIcon: String {
        if probing { return "xmark" }                       // 발동 중 → 취소
        return drawerOpen ? "chevron.right" : "chevron.left"
    }
}

/// 같은 도크에 쌓인 칩들의 자연 너비 중 최댓값을 위로 전달한다.
private struct ItemChipWidthKey: PreferenceKey {
    static let defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = max(value, nextValue())
    }
}

/// 칩의 자연 너비를 측정해 올려보내고(`width` 적용 전 크기라 되먹임 루프 없음),
/// 전달받은 공통 너비로 칩을 늘려 모든 칩의 좌우 가장자리를 맞춘다. 콘텐츠는 왼쪽 정렬.
private struct EqualChipWidth: ViewModifier {
    let width: CGFloat?
    func body(content: Content) -> some View {
        content
            .background(
                GeometryReader { geo in
                    Color.clear.preference(key: ItemChipWidthKey.self, value: geo.size.width)
                }
            )
            .frame(width: width, alignment: .leading)
    }
}
