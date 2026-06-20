import SwiftUI

// MARK: - 뽑기 아이템

/// 뽑기로 얻을 수 있는 아이템. 지금은 '자동깃발' 하나뿐이라 항상 깃발이 나온다.
/// 풀을 늘리려면 case와 메타데이터만 추가하면 `RankingStore.draw()`가 그대로 무작위로 뽑는다.
enum GachaItem: String, CaseIterable, Identifiable {
    case flag

    var id: String { rawValue }

    /// 화면에 보일 이름
    var name: String {
        switch self {
        case .flag: return "자동깃발"
        }
    }

    /// 대표 이모지
    var emoji: String {
        switch self {
        case .flag: return "🚩"
        }
    }

    /// 한 줄 설명
    var blurb: String {
        switch self {
        case .flag: return "숫자칸 주변 지뢰에 자동으로 깃발을 꽂아요"
        }
    }
}

// MARK: - 상점

/// 코인 상점 — 코인 잔액 확인 + 광고 보고 무료 코인 받기(하루 한도) + 코인 패키지 구매.
///
/// 결제/광고는 외부 계정·SDK가 필요해, 지금은 **시뮬레이션**으로 동작한다(앱 안에서 UX·경제 흐름을 끝까지 확인 가능).
/// 출시 버전 연동 지점은 두 곳뿐이다.
///  - 구매: `buy(_:)` 안의 코인 지급을 StoreKit 결제(영수증 검증 후 지급)로 교체.
///  - 광고: `RewardedAdView`를 AdMob `GADRewardedAd` 표시로 교체(보상 콜백에서 `claimRewardedAd()`).
struct ShopView: View {
    /// 상점 안의 두 화면 — 코인으로 아이템을 '쓰는' 뽑기와 코인을 '채우는' 충전.
    enum Tab: String, CaseIterable, Identifiable {
        case gacha, coins
        var id: String { rawValue }
        var label: String {
            switch self {
            case .gacha: return "🎰 뽑기"
            case .coins: return "🪙 충전"
            }
        }
    }

    let onClose: () -> Void

    /// 지금 보고 있는 탭(진입점에 따라 처음 값이 다름 — 코인 칩은 충전, 뽑기 카드는 뽑기).
    @State private var tab: Tab
    @ObservedObject private var store = RankingStore.shared

    /// 보상형 광고(시뮬) 표시 중.
    @State private var showingAd = false
    /// 구매 확인 중인 패키지(시뮬 결제).
    @State private var pendingPack: CoinPack?
    /// 하단에 잠깐 떴다 사라지는 안내(보상/충전/획득 결과).
    @State private var toast: String?

    /// 가장 최근에 뽑은 아이템(결과 카드에 보여준다). 아직 안 뽑았으면 nil.
    @State private var lastDrawn: GachaItem?
    /// 결과가 '팡' 튀는 연출용 스케일 트리거.
    @State private var pop = false
    /// 코인이 모자랄 때 카드가 살짝 흔들리는 연출.
    @State private var nope = false

    private let sheetBackground = Theme.surface
    private let gold = Color(red: 0.95, green: 0.78, blue: 0.30)

    /// 진입점이 처음 보여줄 탭을 지정한다(기본은 뽑기).
    init(initialTab: Tab = .gacha, onClose: @escaping () -> Void) {
        self.onClose = onClose
        _tab = State(initialValue: initialTab)
    }

    var body: some View {
        NavigationStack {
            ScrollView(showsIndicators: false) {
                VStack(spacing: 18) {
                    balanceCard
                    tabPicker
                    switch tab {
                    case .gacha:
                        resultCard
                        drawButton
                        inventory
                        earnHint
                    case .coins:
                        freeCoinsSection
                        purchaseSection
                        footnote
                    }
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 20)
                .padding(.top, 18)
                .padding(.bottom, 28)
            }
            .frame(maxWidth: .infinity)
            .background(sheetBackground.ignoresSafeArea())
            .navigationTitle("상점")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("닫기") { onClose() }
                }
            }
        }
        .onAppear { store.refreshDailyRewards() }   // 날짜가 지났으면 오늘 광고 횟수 리셋
        // 보상형 광고(시뮬레이션) — 끝까지 보면 코인 지급.
        .fullScreenCover(isPresented: $showingAd) {
            RewardedAdView {
                showingAd = false
                if let reward = store.claimRewardedAd() {
                    showToast("🪙 +\(reward) 코인 받았어요!")
                }
            }
        }
        // 구매 확인(시뮬 결제)
        .alert("코인 구매", isPresented: Binding(
            get: { pendingPack != nil },
            set: { if !$0 { pendingPack = nil } }
        )) {
            Button("취소", role: .cancel) {}
            Button("구매하기") { if let pack = pendingPack { buy(pack) } }
        } message: {
            if let pack = pendingPack {
                Text("\(pack.title) · \(pack.price)\n코인 \(pack.totalCoins.formatted())개를 받습니다.\n\n(미리보기 — 실제 결제는 진행되지 않아요)")
            }
        }
        .overlay(alignment: .bottom) {
            if let toast { toastView(toast) }
        }
        .animation(.spring(response: 0.35, dampingFraction: 0.8), value: toast)
    }

    // MARK: 잔액 카드

    private var balanceCard: some View {
        VStack(spacing: 8) {
            Text("내 코인")
                .font(.system(size: 13, weight: .semibold))
                .foregroundColor(Theme.textSecondary)
            HStack(spacing: 10) {
                Text("🪙").font(.system(size: 34))
                Text(store.coins.formatted())
                    .font(.system(size: 40, weight: .heavy, design: .rounded))
                    .foregroundColor(Theme.text)
                    .contentTransition(.numericText())
                    .animation(.snappy, value: store.coins)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 22)
        .background(
            RoundedRectangle(cornerRadius: 20)
                .fill(Theme.fill)
                .overlay(RoundedRectangle(cornerRadius: 20).stroke(gold.opacity(0.35), lineWidth: 1.5))
                .shadow(color: gold.opacity(0.18), radius: 18, y: 6)
        )
    }

    // MARK: 탭 전환 — 뽑기 / 충전

    private var tabPicker: some View {
        Picker("", selection: $tab) {
            ForEach(Tab.allCases) { Text($0.label).tag($0) }
        }
        .pickerStyle(.segmented)
    }

    // MARK: 무료 코인 — 광고 보상

    private var freeCoinsSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            sectionLabel("무료 코인", accent: Color(red: 0.20, green: 0.62, blue: 0.50))

            let remaining = store.remainingRewardedAds
            let soldOut = remaining <= 0

            Button {
                watchRewardedAd()
            } label: {
                HStack(spacing: 14) {
                    ZStack {
                        Circle().fill(Color.white.opacity(0.22)).frame(width: 46, height: 46)
                        Image(systemName: "play.rectangle.fill")
                            .font(.system(size: 20, weight: .semibold))
                            .foregroundColor(.white)
                    }
                    VStack(alignment: .leading, spacing: 3) {
                        Text("광고 보고 코인 받기")
                            .font(.system(size: 16, weight: .bold))
                            .foregroundColor(.white)
                        Text(soldOut
                             ? "오늘은 모두 받았어요 · 내일 다시!"
                             : "30초 광고 시청 시 +\(RankingStore.adRewardCoins) 코인")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundColor(.white.opacity(0.9))
                    }
                    Spacer()
                    VStack(spacing: 2) {
                        Text("\(remaining)/\(RankingStore.dailyAdLimit)")
                            .font(.system(size: 16, weight: .heavy, design: .rounded))
                            .foregroundColor(.white)
                        Text("오늘 남음")
                            .font(.system(size: 10, weight: .medium))
                            .foregroundColor(.white.opacity(0.85))
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 16)
                .background(
                    RoundedRectangle(cornerRadius: 16)
                        .fill(LinearGradient(
                            colors: soldOut
                                ? [Color.gray.opacity(0.55), Color.gray.opacity(0.4)]
                                : [Color(red: 0.20, green: 0.66, blue: 0.52), Color(red: 0.16, green: 0.52, blue: 0.42)],
                            startPoint: .topLeading, endPoint: .bottomTrailing))
                        .shadow(color: soldOut ? .clear : Color(red: 0.16, green: 0.52, blue: 0.42).opacity(0.35),
                                radius: 10, y: 5)
                )
            }
            .buttonStyle(.plain)
            .disabled(soldOut)
            .opacity(soldOut ? 0.7 : 1)

            Text("하루 \(RankingStore.dailyAdLimit)번까지 광고를 보고 코인을 받을 수 있어요.")
                .font(.system(size: 11, weight: .medium))
                .foregroundColor(Theme.textTertiary)
        }
    }

    // MARK: 코인 충전 — 패키지

    private var purchaseSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            sectionLabel("코인 충전", accent: gold)
            ForEach(CoinPack.all) { pack in
                packRow(pack)
            }
        }
    }

    private func packRow(_ pack: CoinPack) -> some View {
        Button {
            Haptics.tap()
            pendingPack = pack
        } label: {
            HStack(spacing: 14) {
                ZStack {
                    RoundedRectangle(cornerRadius: 13)
                        .fill(gold.opacity(0.18))
                        .frame(width: 50, height: 50)
                    Text(pack.emoji).font(.system(size: 26))
                }
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        Text(pack.title)
                            .font(.system(size: 16, weight: .bold))
                            .foregroundColor(Theme.text)
                        if pack.featured {
                            Text("BEST")
                                .font(.system(size: 9, weight: .heavy))
                                .foregroundColor(.black)
                                .padding(.horizontal, 6).padding(.vertical, 2)
                                .background(Capsule().fill(gold))
                        }
                    }
                    HStack(spacing: 5) {
                        Text("🪙 \(pack.totalCoins.formatted()) 코인")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundColor(Theme.textSecondary)
                        if pack.bonus > 0 {
                            Text("+\(pack.bonus) 보너스")
                                .font(.system(size: 11, weight: .bold))
                                .foregroundColor(Color(red: 0.20, green: 0.62, blue: 0.50))
                        }
                    }
                }
                Spacer()
                Text(pack.price)
                    .font(.system(size: 15, weight: .bold))
                    .foregroundColor(.white)
                    .padding(.horizontal, 14)
                    .frame(height: 38)
                    .background(Capsule().fill(LinearGradient(
                        colors: [gold, gold.opacity(0.82)],
                        startPoint: .top, endPoint: .bottom)))
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
            .background(
                RoundedRectangle(cornerRadius: 16)
                    .fill(Theme.fill)
                    .overlay(RoundedRectangle(cornerRadius: 16)
                        .stroke(pack.featured ? gold.opacity(0.55) : Theme.border.opacity(0.4),
                                lineWidth: pack.featured ? 1.5 : 1))
            )
        }
        .buttonStyle(.plain)
    }

    // MARK: 아이템 뽑기 — 결과 카드 (뽑기 전엔 🎰, 뽑은 뒤엔 아이템)

    private var resultCard: some View {
        VStack(spacing: 12) {
            ZStack {
                RoundedRectangle(cornerRadius: 24)
                    .fill(LinearGradient(colors: [gold.opacity(0.22), gold.opacity(0.06)],
                                         startPoint: .top, endPoint: .bottom))
                    .overlay(RoundedRectangle(cornerRadius: 24).stroke(gold.opacity(0.45), lineWidth: 1.5))
                    .shadow(color: gold.opacity(0.25), radius: 18, y: 6)
                    .frame(height: 196)

                Text(lastDrawn?.emoji ?? "🎰")
                    .font(.system(size: 88))
                    .scaleEffect(pop ? 1.0 : 0.7)
                    .rotationEffect(.degrees(nope ? 5 : 0))
            }
            Text(lastDrawn?.name ?? "무엇이 나올까?")
                .font(.system(size: 18, weight: .bold))
                .foregroundColor(Theme.text)
            Text(lastDrawn?.blurb ?? "코인을 써서 아이템을 뽑아보세요")
                .font(.system(size: 13, weight: .medium))
                .foregroundColor(Theme.textSecondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    // MARK: 뽑기 버튼

    private var drawButton: some View {
        Button { performDraw() } label: {
            HStack(spacing: 8) {
                Text("뽑기").font(.system(size: 18, weight: .heavy))
                Text("· \(RankingStore.drawCost) 코인")
                    .font(.system(size: 15, weight: .semibold)).opacity(0.95)
            }
            .foregroundColor(store.canDraw ? .white : Theme.textTertiary)
            .frame(maxWidth: .infinity).frame(height: 56)
            .background(
                RoundedRectangle(cornerRadius: 16)
                    .fill(store.canDraw
                          ? AnyShapeStyle(LinearGradient(colors: [gold, gold.opacity(0.82)],
                                                         startPoint: .top, endPoint: .bottom))
                          : AnyShapeStyle(Theme.fill))
                    .shadow(color: store.canDraw ? gold.opacity(0.4) : .clear, radius: 10, y: 5)
            )
        }
        .buttonStyle(.plain)
        .disabled(!store.canDraw)
    }

    // MARK: 보유 아이템

    private var inventory: some View {
        VStack(alignment: .leading, spacing: 10) {
            sectionLabel("보유 아이템", accent: gold)
            ForEach(GachaItem.allCases) { item in
                HStack(spacing: 12) {
                    Text(item.emoji).font(.system(size: 26))
                    VStack(alignment: .leading, spacing: 2) {
                        Text(item.name)
                            .font(.system(size: 15, weight: .bold))
                            .foregroundColor(Theme.text)
                        Text(item.blurb)
                            .font(.system(size: 11, weight: .medium))
                            .foregroundColor(Theme.textSecondary)
                    }
                    Spacer()
                    Text("×\(owned(item))")
                        .font(.system(size: 18, weight: .heavy, design: .rounded))
                        .foregroundColor(Theme.text)
                        .contentTransition(.numericText())
                }
                .padding(.horizontal, 14).padding(.vertical, 12)
                .background(RoundedRectangle(cornerRadius: 12).fill(Theme.fill))
            }
        }
        .animation(.snappy, value: store.ownedFlags)
    }

    /// 아이템별 보유 수.
    private func owned(_ item: GachaItem) -> Int {
        switch item {
        case .flag: return store.ownedFlags
        }
    }

    // MARK: 코인 모으는 법 안내

    private var earnHint: some View {
        VStack(spacing: 4) {
            if !store.canDraw {
                Text("코인이 부족해요 · 충전 탭에서 채울 수 있어요")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundColor(gold)
            }
            Text("코인은 솔로 클리어(초급 1·중급 5·고급 10·최고급 20)와\n황금지뢰 발견(+\(RankingStore.goldenMineReward))으로도 모을 수 있어요")
                .font(.system(size: 11, weight: .medium))
                .foregroundColor(Theme.textTertiary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.top, 2)
    }

    // MARK: 안내

    private var footnote: some View {
        Text("결제는 출시 버전에서 App Store 결제로 연결됩니다. 코인은 계정 연동 시 클라우드에 안전하게 보관돼요.")
            .font(.system(size: 11))
            .foregroundColor(Theme.textTertiary)
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity)
            .padding(.top, 4)
    }

    private func sectionLabel(_ text: String, accent: Color) -> some View {
        HStack(spacing: 7) {
            Circle().fill(accent).frame(width: 7, height: 7)
            Text(text)
                .font(.system(size: 13, weight: .bold))
                .foregroundColor(Theme.textSecondary)
            Spacer()
        }
    }

    private func toastView(_ msg: String) -> some View {
        Text(msg)
            .font(.system(size: 14, weight: .bold))
            .foregroundColor(.white)
            .padding(.horizontal, 20)
            .padding(.vertical, 12)
            .background(Capsule().fill(Color.black.opacity(0.82)))
            .padding(.bottom, 30)
            .transition(.move(edge: .bottom).combined(with: .opacity))
    }

    // MARK: 동작

    /// 광고 보고 코인 받기 — 실제 AdMob 보상형 광고를 띄운다.
    /// 광고가 아직 준비되지 않았거나(로딩 중·노필) SDK가 없으면 기존 시뮬레이션 광고로 폴백한다.
    /// 보상 지급은 두 경로 모두 `store.claimRewardedAd()`로 처리해 하루 한도 규칙을 지킨다.
    private func watchRewardedAd() {
        Haptics.tap()
        let presented = RewardedAdManager.shared.present {
            if let reward = store.claimRewardedAd() {
                showToast("🪙 +\(reward) 코인 받았어요!")
            }
        }
        if !presented {
            showingAd = true   // 광고 미준비(개발/오프라인) → 시뮬레이션 폴백
        }
    }

    /// 코인 패키지 구매(시뮬레이션). 출시 버전에서는 여기서 StoreKit 결제 + 영수증 검증 후 지급한다.
    private func buy(_ pack: CoinPack) {
        store.addCoins(pack.totalCoins)
        Haptics.notify(.success)
        showToast("🪙 \(pack.totalCoins.formatted()) 코인 충전 완료!")
    }

    /// 코인을 써서 아이템을 뽑는다. 코인 차감·지급은 `RankingStore.draw()`가 담당한다.
    private func performDraw() {
        guard let item = store.draw() else {
            // 코인 부족 — 가볍게 흔들고 알린다.
            Haptics.tap()
            withAnimation(.easeInOut(duration: 0.08).repeatCount(3, autoreverses: true)) { nope = true }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { nope = false }
            return
        }
        Haptics.notify(.success)
        lastDrawn = item
        pop = false
        withAnimation(.spring(response: 0.4, dampingFraction: 0.5)) { pop = true }
        showToast("\(item.emoji) \(item.name) 획득!")
    }

    /// 하단 토스트를 잠깐 띄웠다 자동으로 내린다.
    private func showToast(_ msg: String) {
        toast = msg
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.8) {
            if toast == msg { toast = nil }
        }
    }
}

// MARK: - 코인 패키지

/// 충전 가능한 코인 패키지. id는 출시 시 StoreKit 상품 ID로 매핑하면 된다.
struct CoinPack: Identifiable {
    let id: String          // 예) "coins.handful" → App Store 상품 ID
    let emoji: String
    let title: String
    let coins: Int          // 기본 지급 코인
    let bonus: Int          // 보너스 코인(표시용 강조)
    let price: String       // 표시 가격(현지 통화는 출시 시 StoreKit에서 자동)
    let featured: Bool

    /// 실제로 지급되는 총 코인.
    var totalCoins: Int { coins + bonus }

    static let all: [CoinPack] = [
        CoinPack(id: "coins.handful", emoji: "🪙", title: "한 줌",
                 coins: 100, bonus: 0,   price: "₩1,500",  featured: false),
        CoinPack(id: "coins.pouch",   emoji: "💰", title: "주머니",
                 coins: 500, bonus: 50,  price: "₩7,500",  featured: false),
        CoinPack(id: "coins.sack",    emoji: "🎁", title: "한 자루",
                 coins: 1200, bonus: 200, price: "₩15,000", featured: false),
        CoinPack(id: "coins.chest",   emoji: "🧰", title: "보물 상자",
                 coins: 3000, bonus: 800, price: "₩29,000", featured: true),
    ]
}

// MARK: - 보상형 광고 (시뮬레이션)

/// 보상형 광고 플레이어 — 지금은 **시뮬레이션**(짧은 카운트다운)으로 동작한다.
/// 끝까지 보면 `onReward()`가 호출되어 호출부에서 코인을 지급한다.
///
/// 출시 연동: 이 뷰를 AdMob `GADRewardedAd`로 교체하고,
/// `present(fromRootViewController:)`의 `userDidEarnReward` 콜백에서 `onReward()`를 호출하면 된다.
struct RewardedAdView: View {
    /// 광고를 끝까지 본 뒤 "보상 받기"를 눌렀을 때(= 코인 지급 시점).
    var onReward: () -> Void

    /// 시뮬레이션 광고 길이(초). 실제 보상형 광고는 보통 15~30초다.
    private let duration = 4
    @State private var secondsLeft = 4
    @State private var finished = false

    private let gold = Color(red: 0.95, green: 0.78, blue: 0.30)

    var body: some View {
        ZStack {
            Color.black.opacity(0.94).ignoresSafeArea()

            VStack(spacing: 0) {
                topBar
                Spacer()
                fakeCreative
                Spacer()
                bottomBar
            }
            .padding(24)
        }
        .task { await runCountdown() }
    }

    /// 상단: AD 배지 + 남은 시간(끝나기 전엔 닫기 불가 → 보상 보장).
    private var topBar: some View {
        HStack {
            Text("AD")
                .font(.system(size: 12, weight: .heavy))
                .foregroundColor(.black)
                .padding(.horizontal, 8).padding(.vertical, 3)
                .background(RoundedRectangle(cornerRadius: 5).fill(Color.yellow))
            Spacer()
            if !finished {
                Text("\(secondsLeft)초")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(.white.opacity(0.7))
            }
        }
    }

    /// 가운데: 가짜 광고 크리에이티브(미리보기임을 분명히 표시).
    private var fakeCreative: some View {
        VStack(spacing: 14) {
            Text("💣").font(.system(size: 72))
            Text("지뢰 마스터")
                .font(.system(size: 24, weight: .heavy, design: .rounded))
                .foregroundColor(.white)
            Text("광고 미리보기")
                .font(.system(size: 13, weight: .medium))
                .foregroundColor(.white.opacity(0.55))
        }
    }

    /// 하단: 시청 중엔 진행바, 끝나면 "보상 받기" 버튼.
    private var bottomBar: some View {
        VStack(spacing: 12) {
            if finished {
                Button { onReward() } label: {
                    Label("보상 받기 (+\(RankingStore.adRewardCoins) 코인)", systemImage: "checkmark.circle.fill")
                        .font(.system(size: 16, weight: .bold))
                        .foregroundColor(.black)
                        .frame(maxWidth: .infinity)
                        .frame(height: 52)
                        .background(Capsule().fill(gold))
                }
                .buttonStyle(.plain)
            } else {
                ProgressView(value: Double(duration - secondsLeft), total: Double(duration))
                    .tint(gold)
                Text("광고를 끝까지 보면 코인을 받아요")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundColor(.white.opacity(0.7))
            }
            Text("실제 광고는 출시 버전에서 표시됩니다")
                .font(.system(size: 10, weight: .medium))
                .foregroundColor(.white.opacity(0.4))
        }
    }

    /// 1초씩 카운트다운 → 끝나면 보상 버튼을 노출한다.
    private func runCountdown() async {
        for s in stride(from: duration, through: 1, by: -1) {
            secondsLeft = s
            try? await Task.sleep(nanoseconds: 1_000_000_000)
        }
        secondsLeft = 0
        withAnimation { finished = true }
    }
}
