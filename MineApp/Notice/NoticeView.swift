import SwiftUI

// MARK: - 공지 목록 화면

/// 공지사항 목록 시트 — 고정 공지를 위로, 나머지를 최신순으로 보여준다.
struct NoticeListView: View {
    let onClose: () -> Void
    @ObservedObject private var store = NoticeStore.shared

    private let sheetBackground = Theme.surface

    var body: some View {
        NavigationStack {
            Group {
                if store.notices.isEmpty {
                    emptyState
                } else {
                    ScrollView(showsIndicators: false) {
                        LazyVStack(spacing: 12) {
                            ForEach(store.notices) { noticeCard($0) }
                        }
                        .padding(.horizontal, 20)
                        .padding(.vertical, 20)
                    }
                }
            }
            .frame(maxWidth: .infinity)
            .background(sheetBackground.ignoresSafeArea())
            .navigationTitle("공지사항")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("닫기") { onClose() }
                }
            }
        }
        .task {
            await store.reload()
            store.markAllSeen()
        }
    }

    /// 공지 한 장 — 제목 + 날짜 + 본문(고정 공지는 핀 배지).
    private func noticeCard(_ notice: Notice) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                if notice.pinned {
                    HStack(spacing: 3) {
                        Image(systemName: "pin.fill").font(.system(size: 10, weight: .bold))
                        Text("고정").font(.system(size: 11, weight: .bold))
                    }
                    .foregroundColor(accent)
                    .padding(.horizontal, 7).padding(.vertical, 3)
                    .background(Capsule().fill(accent.opacity(0.15)))
                }
                Text(notice.title)
                    .font(.system(size: 16, weight: .bold))
                    .foregroundColor(Theme.text)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
            }
            Text(notice.dateText)
                .font(.system(size: 11, weight: .medium))
                .foregroundColor(Theme.textTertiary)
            if !notice.body.isEmpty {
                Text(notice.body)
                    .font(.system(size: 14))
                    .foregroundColor(Theme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 2)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 16)
        .padding(.vertical, 14)
        .background(RoundedRectangle(cornerRadius: 14).fill(Theme.fill))
    }

    private var emptyState: some View {
        VStack(spacing: 12) {
            Image(systemName: "bell.slash")
                .font(.system(size: 40, weight: .light))
                .foregroundColor(Theme.textTertiary)
            Text("등록된 공지가 없어요")
                .font(.system(size: 15, weight: .medium))
                .foregroundColor(Theme.textSecondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private let accent = Color(red: 0.25, green: 0.55, blue: 0.95)
}

// MARK: - 시작 팝업

/// 앱 시작 시 한 번 뜨는 공지 팝업 — "오늘은 그만 보기"와 "닫기"를 제공한다.
struct NoticePopupView: View {
    let notice: Notice
    let onDismiss: () -> Void
    let onDontShowToday: () -> Void

    private let accent = Color(red: 0.25, green: 0.55, blue: 0.95)

    var body: some View {
        ZStack {
            // 뒤 배경을 어둡게 — 바깥을 탭하면 닫힌다(오늘 그만 보기는 아님).
            Color.black.opacity(0.5)
                .ignoresSafeArea()
                .onTapGesture(perform: onDismiss)

            VStack(spacing: 0) {
                // 헤더
                HStack(spacing: 8) {
                    Image(systemName: "megaphone.fill")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundColor(accent)
                    Text("공지")
                        .font(.system(size: 13, weight: .bold))
                        .foregroundColor(Theme.textSecondary)
                    Spacer()
                    Text(notice.dateText)
                        .font(.system(size: 11, weight: .medium))
                        .foregroundColor(Theme.textTertiary)
                }
                .padding(.horizontal, 20)
                .padding(.top, 20)
                .padding(.bottom, 12)

                // 제목 + 본문(길면 스크롤)
                ScrollView(showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 10) {
                        Text(notice.title)
                            .font(.system(size: 19, weight: .heavy))
                            .foregroundColor(Theme.text)
                            .fixedSize(horizontal: false, vertical: true)
                        if !notice.body.isEmpty {
                            Text(notice.body)
                                .font(.system(size: 15))
                                .foregroundColor(Theme.textSecondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 20)
                    .padding(.bottom, 16)
                }
                .frame(maxHeight: 340)

                Divider()

                // 하단 액션 — 오늘은 그만 보기 / 닫기
                HStack(spacing: 0) {
                    Button(action: onDontShowToday) {
                        Text("오늘은 그만 보기")
                            .font(.system(size: 15, weight: .medium))
                            .foregroundColor(Theme.textSecondary)
                            .frame(maxWidth: .infinity, minHeight: 50)
                    }
                    .buttonStyle(.plain)

                    Divider().frame(height: 28)

                    Button(action: onDismiss) {
                        Text("닫기")
                            .font(.system(size: 15, weight: .bold))
                            .foregroundColor(accent)
                            .frame(maxWidth: .infinity, minHeight: 50)
                    }
                    .buttonStyle(.plain)
                }
            }
            .frame(maxWidth: 360)
            .background(RoundedRectangle(cornerRadius: 20).fill(Theme.surface))
            .overlay(RoundedRectangle(cornerRadius: 20).stroke(Theme.border.opacity(0.4), lineWidth: 1))
            .shadow(color: .black.opacity(0.25), radius: 24, y: 10)
            .padding(.horizontal, 28)
        }
    }
}
