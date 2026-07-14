import SwiftUI

// MARK: - 선물함 목록 화면

/// 선물함 시트 — 운영이 보낸 선물을 최신순으로 보여주고, "받기"로 코인·아이템을 지급한다.
struct MailListView: View {
    let onClose: () -> Void
    @ObservedObject private var store = MailStore.shared

    private let sheetBackground = Theme.surface
    private let accent = Color(red: 0.95, green: 0.62, blue: 0.25)   // 선물 느낌의 따뜻한 앰버.

    var body: some View {
        NavigationStack {
            Group {
                if store.gifts.isEmpty {
                    emptyState
                } else {
                    ScrollView(showsIndicators: false) {
                        LazyVStack(spacing: 12) {
                            ForEach(store.gifts) { giftCard($0) }
                        }
                        .padding(.horizontal, 20)
                        .padding(.vertical, 20)
                    }
                }
            }
            .frame(maxWidth: .infinity)
            .background(sheetBackground.ignoresSafeArea())
            .navigationTitle("선물함")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("닫기") { onClose() }
                }
            }
        }
        .task { await store.reload() }
    }

    /// 선물 한 장 — 제목 + 날짜 + 본문 + 보상 요약 + 받기 버튼(받았으면 완료 표시).
    private func giftCard(_ gift: MailGift) -> some View {
        let claimed = store.isClaimed(gift.id)
        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Image(systemName: "gift.fill")
                    .font(.system(size: 14, weight: .bold))
                    .foregroundColor(accent)
                Text(gift.title)
                    .font(.system(size: 16, weight: .bold))
                    .foregroundColor(Theme.text)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
            }
            Text(gift.dateText)
                .font(.system(size: 11, weight: .medium))
                .foregroundColor(Theme.textTertiary)
            if !gift.body.isEmpty {
                Text(gift.body)
                    .font(.system(size: 14))
                    .foregroundColor(Theme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 2)
            }

            // 보상 요약 칩 + 받기 버튼
            HStack(spacing: 10) {
                Text(gift.rewardSummary)
                    .font(.system(size: 14, weight: .bold))
                    .foregroundColor(Theme.text)
                    .padding(.horizontal, 12).padding(.vertical, 7)
                    .background(Capsule().fill(accent.opacity(0.15)))
                Spacer(minLength: 0)
                claimButton(gift, claimed: claimed)
            }
            .padding(.top, 6)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 16)
        .padding(.vertical, 14)
        .background(RoundedRectangle(cornerRadius: 14).fill(Theme.fill))
        .overlay(RoundedRectangle(cornerRadius: 14)
            .stroke(claimed ? Color.clear : accent.opacity(0.35), lineWidth: 1))
    }

    private func claimButton(_ gift: MailGift, claimed: Bool) -> some View {
        Button {
            guard !claimed else { return }
            Haptics.tap()
            store.claim(gift)
        } label: {
            HStack(spacing: 5) {
                Image(systemName: claimed ? "checkmark" : "tray.and.arrow.down.fill")
                    .font(.system(size: 12, weight: .bold))
                Text(claimed ? "받음" : "받기")
                    .font(.system(size: 14, weight: .bold))
            }
            .foregroundColor(claimed ? Theme.textTertiary : .white)
            .padding(.horizontal, 16).padding(.vertical, 8)
            .background(Capsule().fill(claimed ? Theme.fill : accent))
            .overlay(Capsule().stroke(claimed ? Theme.border.opacity(0.5) : .clear, lineWidth: 1))
        }
        .buttonStyle(.plain)
        .disabled(claimed)
    }

    private var emptyState: some View {
        VStack(spacing: 12) {
            Image(systemName: "gift")
                .font(.system(size: 40, weight: .light))
                .foregroundColor(Theme.textTertiary)
            Text("받을 선물이 없어요")
                .font(.system(size: 15, weight: .medium))
                .foregroundColor(Theme.textSecondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
