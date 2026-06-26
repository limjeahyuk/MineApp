import SwiftUI

/// 업적 탭 — 도전과제 진행/달성과 칭호(착용·코인 구매)를 한 화면에서 본다.
/// 데이터는 `RankingStore`(보유/장착/진행도)와 `Title.all`(카탈로그)에서 읽는다.
/// UI 패턴은 상점의 색상 테마 갤러리(카드+구매 다이얼로그+토스트)를 본떴다.
struct AchievementsView: View {
    let onClose: () -> Void
    @ObservedObject private var store = RankingStore.shared

    enum Tab: String, CaseIterable, Identifiable {
        case challenges = "도전과제"
        case titles = "칭호"
        var id: String { rawValue }
    }
    @State private var tab: Tab = .challenges
    /// 구매 확인을 기다리는 칭호(있으면 확인 다이얼로그 표시).
    @State private var pendingPurchase: Title?
    /// 하단에 잠깐 떴다 사라지는 안내.
    @State private var toast: String?

    var body: some View {
        NavigationStack {
            VStack(spacing: 14) {
                Picker("", selection: $tab) {
                    ForEach(Tab.allCases) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)

                ScrollView(showsIndicators: false) {
                    Group {
                        switch tab {
                        case .challenges: challengesSection
                        case .titles:     titlesSection
                        }
                    }
                    .padding(.bottom, 24)
                }
            }
            .padding(.horizontal, 18)
            .padding(.top, 12)
            .frame(maxWidth: .infinity)
            .background(Theme.surface.ignoresSafeArea())
            .navigationTitle("업적")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) { Button("닫기") { onClose() } }
            }
        }
        .confirmationDialog("칭호 구매", isPresented: Binding(
            get: { pendingPurchase != nil },
            set: { if !$0 { pendingPurchase = nil } }
        ), presenting: pendingPurchase) { t in
            Button("\((t.purchaseCost ?? 0).formatted())코인에 구매") { buy(t) }
            Button("취소", role: .cancel) {}
        } message: { t in
            Text("‘\(t.name)’ 칭호를 \((t.purchaseCost ?? 0).formatted())코인에 구매합니다.\n지금 \(store.coins.formatted())코인 보유 중이에요.")
        }
        .overlay(alignment: .bottom) {
            if let toast {
                Text(toast)
                    .font(.system(size: 13, weight: .bold))
                    .foregroundColor(.white)
                    .padding(.horizontal, 18).padding(.vertical, 10)
                    .background(Capsule().fill(Color.black.opacity(0.82)))
                    .padding(.bottom, 12)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(.spring(response: 0.35, dampingFraction: 0.8), value: toast)
        // 진입 시 최신 평가(혹시 모를 누락분 해금). 배너는 띄우지 않는다(시트 위라 안 보이므로).
        // 일일 도전과제도 자정을 넘겨 재진입했으면 새로 갱신한다.
        .onAppear {
            store.refreshAchievements(announce: false)
            store.refreshDailyRewards()
        }
    }

    // MARK: - 도전과제 탭

    /// 일일 도전과제(코인 보상) 강조색 — 황금지뢰 금색(보상감).
    private let goldAccent = Color(red: 0.96, green: 0.76, blue: 0.24)

    /// 위: 매일 갱신되는 일일 도전과제(코인), 아래: 장기 업적(칭호 해금).
    private var challengesSection: some View {
        VStack(spacing: 20) {
            dailySection
            achievementsList
        }
    }

    // MARK: 오늘의 도전과제(일일)

    private var dailySection: some View {
        VStack(spacing: 10) {
            HStack {
                Text("오늘의 도전과제")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(Theme.textSecondary)
                Spacer()
                HStack(spacing: 4) {
                    GoldenMineIcon(size: 13)
                    Text(store.coins.formatted())
                        .font(.system(size: 13, weight: .bold))
                        .foregroundColor(Theme.textSecondary)
                        .contentTransition(.numericText())
                }
            }
            ForEach(store.todaysChallenges()) { dailyRow($0) }
            Text("매일 자정에 새로 갱신돼요. 달성하면 코인을 받을 수 있어요.")
                .font(.system(size: 11))
                .foregroundColor(Theme.textTertiary)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func dailyRow(_ c: DailyChallenge) -> some View {
        let s = store.dailyState(c.kind)
        return HStack(spacing: 12) {
            ZStack {
                Circle().fill((s.done ? goldAccent : Color.gray).opacity(0.16))
                    .frame(width: 44, height: 44)
                Image(systemName: c.icon)
                    .font(.system(size: 18, weight: .bold))
                    .foregroundColor(s.done ? goldAccent : Theme.textSecondary)
            }
            VStack(alignment: .leading, spacing: 5) {
                Text(c.title)
                    .font(.system(size: 15, weight: .bold))
                    .foregroundColor(Theme.text)
                    .lineLimit(1)
                if s.claimed {
                    HStack(spacing: 4) {
                        Image(systemName: "checkmark.seal.fill")
                        Text("보상을 받았어요")
                    }
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(Theme.textTertiary)
                } else {
                    progressBar(s.target > 0 ? Double(s.current) / Double(s.target) : 0, color: goldAccent)
                    Text("\(s.current) / \(s.target)")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundColor(Theme.textTertiary)
                }
            }
            Spacer()
            dailyTrailing(c, done: s.done, claimed: s.claimed)
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 14).fill(Theme.fill.opacity(0.5)))
    }

    /// 일일 미션 카드 오른쪽 — 받음 체크 / [받기] 버튼 / (미달성) 보상 표시.
    @ViewBuilder
    private func dailyTrailing(_ c: DailyChallenge, done: Bool, claimed: Bool) -> some View {
        if claimed {
            Image(systemName: "checkmark.circle.fill")
                .font(.system(size: 22, weight: .bold))
                .foregroundColor(goldAccent.opacity(0.55))
        } else if done {
            Button { claimDaily(c) } label: {
                HStack(spacing: 3) {
                    GoldenMineIcon(size: 13)
                    Text("받기 +\(c.reward)")
                }
                .font(.system(size: 13, weight: .bold))
                .foregroundColor(Color(red: 0.25, green: 0.16, blue: 0.0))   // 금색 위 짙은 글씨(대비)
                .padding(.horizontal, 13).padding(.vertical, 8)
                .background(Capsule().fill(goldAccent))
            }
            .buttonStyle(.plain)
        } else {
            HStack(spacing: 3) {
                GoldenMineIcon(size: 12)
                Text("+\(c.reward)")
            }
            .font(.system(size: 12, weight: .bold))
            .foregroundColor(Theme.textTertiary)
        }
    }

    // MARK: 장기 업적(칭호 해금)

    private var achievementsList: some View {
        let total = Title.achievements.count
        let done = Title.achievements.filter { store.owns(titleID: $0.id) }.count
        return VStack(spacing: 10) {
            HStack {
                Text("업적 · 달성 \(done) / 전체 \(total)")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(Theme.textSecondary)
                Spacer()
            }
            ForEach(Title.achievements) { achievementRow($0) }
        }
    }

    private func achievementRow(_ t: Title) -> some View {
        let done = store.owns(titleID: t.id)
        let masked = t.hidden && !done            // 히든이고 아직 미달성이면 가린다
        let accent = done ? t.rarity.color : Theme.textSecondary
        return HStack(spacing: 12) {
            ZStack {
                Circle().fill((done ? t.rarity.color : Color.gray).opacity(0.16))
                    .frame(width: 44, height: 44)
                Image(systemName: masked ? "questionmark" : (done ? "checkmark" : "rosette"))
                    .font(.system(size: 18, weight: .bold))
                    .foregroundColor(accent)
            }
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Text(masked ? "???" : t.name)
                        .font(.system(size: 15, weight: .bold))
                        .foregroundColor(Theme.text)
                        .lineLimit(1)
                    if !masked { rarityTag(t.rarity) }
                    Spacer()
                    if done {
                        HStack(spacing: 3) {
                            Image(systemName: "checkmark.seal.fill")
                            Text("획득")
                        }
                        .font(.system(size: 11, weight: .bold))
                        .foregroundColor(t.rarity.color)
                    }
                }
                Text(masked ? "히든 업적 · 숨겨진 조건을 달성하면 공개돼요" : t.hint)
                    .font(.system(size: 12))
                    .foregroundColor(Theme.textSecondary)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
                if !done, !masked, let goal = t.goal {
                    let p = store.goalProgress(goal)
                    let frac = p.target > 0 ? Double(p.current) / Double(p.target) : 0
                    progressBar(frac, color: t.rarity.color)
                    Text(store.goalDisplay(goal))
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundColor(Theme.textTertiary)
                }
            }
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 14).fill(Theme.fill.opacity(0.5)))
    }

    // MARK: - 칭호 탭

    private var titlesSection: some View {
        VStack(spacing: 12) {
            HStack {
                Text("내 칭호")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(Theme.textSecondary)
                Spacer()
                HStack(spacing: 4) {
                    GoldenMineIcon(size: 13)
                    Text(store.coins.formatted())
                        .font(.system(size: 13, weight: .bold))
                        .foregroundColor(Theme.textSecondary)
                        .contentTransition(.numericText())
                }
            }
            previewCard
            ForEach(Title.all) { titleRow($0) }
            Text("도전과제를 깨거나 코인으로 칭호를 얻고, 탭하면 착용돼요. 착용한 칭호는 대전·랭킹에서 이름 밑에 보여요.")
                .font(.system(size: 11))
                .foregroundColor(Theme.textTertiary)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    /// "이렇게 보여요" — 닉네임 + 지금 착용한 칭호 미리보기.
    private var previewCard: some View {
        VStack(spacing: 8) {
            Text("이렇게 보여요")
                .font(.system(size: 11, weight: .semibold))
                .foregroundColor(Theme.textSecondary)
            Text(store.nickname)
                .font(.system(size: 18, weight: .bold))
                .foregroundColor(Theme.text)
            if store.equippedTitleName.isEmpty {
                Text("칭호 미착용")
                    .font(.system(size: 12))
                    .foregroundColor(Theme.textTertiary)
            } else {
                TitleBadgeView(name: store.equippedTitleName, size: 11)
                Button {
                    store.equip(nil); Haptics.tap()
                } label: {
                    Text("칭호 떼기")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundColor(Theme.textSecondary)
                }
                .buttonStyle(.plain)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 16)
        .background(RoundedRectangle(cornerRadius: 16).fill(Theme.fill))
    }

    private func titleRow(_ t: Title) -> some View {
        let state = store.titleState(t)
        let owned = (state == .equipped || state == .owned)
        let masked = t.hidden && !owned
        let equipped = (state == .equipped)
        return Button {
            tapTitle(t)
        } label: {
            HStack(spacing: 12) {
                ZStack {
                    Circle().fill((owned ? t.rarity.color : Color.gray).opacity(0.16))
                        .frame(width: 40, height: 40)
                    Image(systemName: masked ? "questionmark" : (owned ? "rosette" : "lock.fill"))
                        .font(.system(size: 16, weight: .bold))
                        .foregroundColor(owned ? t.rarity.color : Theme.textSecondary)
                }
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        Text(masked ? "???" : t.name)
                            .font(.system(size: 15, weight: .bold))
                            .foregroundColor(Theme.text)
                            .lineLimit(1)
                        if !masked { rarityTag(t.rarity) }
                    }
                    Text(masked ? "히든 칭호" : sourceText(t))
                        .font(.system(size: 11))
                        .foregroundColor(Theme.textTertiary)
                        .lineLimit(1)
                }
                Spacer()
                trailing(state)
            }
            .padding(12)
            .background(
                RoundedRectangle(cornerRadius: 14)
                    .fill(equipped ? t.rarity.color.opacity(0.14) : Theme.fill.opacity(0.5))
                    .overlay(RoundedRectangle(cornerRadius: 14)
                        .stroke(equipped ? t.rarity.color.opacity(0.6) : Color.clear, lineWidth: 1.2))
            )
        }
        .buttonStyle(.plain)
    }

    /// 칭호 행 오른쪽 상태 — 착용 중 / 착용 / 가격(구매) / 잠금.
    @ViewBuilder
    private func trailing(_ state: TitleState) -> some View {
        switch state {
        case .equipped:
            HStack(spacing: 3) {
                Image(systemName: "checkmark.circle.fill")
                Text("착용 중")
            }
            .font(.system(size: 12, weight: .bold))
            .foregroundColor(Theme.text)
        case .owned:
            Text("착용")
                .font(.system(size: 12, weight: .semibold))
                .foregroundColor(Theme.textSecondary)
        case .purchasable(let cost, let affordable):
            HStack(spacing: 3) {
                GoldenMineIcon(size: 12)
                Text(cost.formatted())
            }
            .font(.system(size: 12, weight: .bold))
            .foregroundColor(affordable ? Theme.text : Theme.textTertiary)
        case .locked:
            Image(systemName: "lock.fill")
                .font(.system(size: 12, weight: .bold))
                .foregroundColor(Theme.textTertiary)
        }
    }

    // MARK: - 동작

    private func tapTitle(_ t: Title) {
        switch store.titleState(t) {
        case .equipped:
            store.equip(nil); Haptics.tap()                 // 한 번 더 누르면 떼기
        case .owned:
            store.equip(t.id); Haptics.tap()
        case .purchasable:
            pendingPurchase = t
        case .locked:
            Haptics.notify(.warning)
            showToast(t.hidden ? "히든 칭호예요 · 숨겨진 조건을 달성하면 열려요"
                               : "도전과제를 달성하면 열려요")
        }
    }

    private func buy(_ t: Title) {
        guard let cost = t.purchaseCost else { return }
        guard store.coins >= cost else {
            Haptics.notify(.error)
            showToast("코인이 부족해요 · 상점에서 충전할 수 있어요")
            return
        }
        if store.purchaseTitle(t.id) {
            Haptics.notify(.success)
            showToast("‘\(t.name)’ 칭호를 착용했어요!")
        }
    }

    /// 일일 미션 보상 받기 — 달성·미수령이면 코인을 지급하고 안내한다.
    private func claimDaily(_ c: DailyChallenge) {
        guard let reward = store.claimDaily(c.kind) else { return }
        Haptics.notify(.success)
        showToast("일일 보상 +\(reward) 코인을 받았어요!")
    }

    // MARK: - 작은 헬퍼

    private func rarityTag(_ r: TitleRarity) -> some View {
        Text(r.label)
            .font(.system(size: 9, weight: .bold))
            .foregroundColor(r.color)
            .padding(.horizontal, 6).padding(.vertical, 2)
            .background(Capsule().fill(r.color.opacity(0.15)))
    }

    private func progressBar(_ fraction: Double, color: Color) -> some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(Theme.fill)
                Capsule().fill(color).frame(width: max(0, min(1, fraction)) * geo.size.width)
            }
        }
        .frame(height: 6)
    }

    /// 칭호 출처 설명(보유/공개 상태에서 보임).
    private func sourceText(_ t: Title) -> String {
        switch t.source {
        case .starter:        return "\(t.rarity.label) · 기본 제공"
        case .achievement:    return "\(t.rarity.label) · 도전과제 보상 — \(t.hint)"
        case .purchase:       return "\(t.rarity.label) · 코인 구매"
        }
    }

    private func showToast(_ msg: String) {
        toast = msg
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.8) {
            if toast == msg { toast = nil }
        }
    }
}

// MARK: - 해금 축하 배너

/// 새 칭호를 얻었을 때 화면 상단에 잠깐 뜨는 배너. `RootView`가 `pendingUnlockToast`를 보고 띄운다.
struct TitleUnlockBanner: View {
    let title: Title

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "rosette")
                .font(.system(size: 20, weight: .bold))
                .foregroundColor(title.rarity.color)
            VStack(alignment: .leading, spacing: 2) {
                Text("새 칭호 획득!")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundColor(Theme.textSecondary)
                Text(title.name)
                    .font(.system(size: 15, weight: .bold))
                    .foregroundColor(Theme.text)
            }
            Spacer()
            Text(title.rarity.label)
                .font(.system(size: 10, weight: .bold))
                .foregroundColor(title.rarity.color)
                .padding(.horizontal, 8).padding(.vertical, 3)
                .background(Capsule().fill(title.rarity.color.opacity(0.16)))
        }
        .padding(.horizontal, 14).padding(.vertical, 10)
        .background(
            RoundedRectangle(cornerRadius: 14)
                .fill(Theme.surface)
                .overlay(RoundedRectangle(cornerRadius: 14)
                    .stroke(title.rarity.color.opacity(0.5), lineWidth: 1))
                .shadow(color: .black.opacity(0.25), radius: 12, y: 4)
        )
        .padding(.horizontal, 16)
    }
}
