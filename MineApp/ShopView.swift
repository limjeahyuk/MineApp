import SwiftUI

// MARK: - 뽑기 아이템

/// 뽑기로 얻을 수 있는 아이템. 풀에 case와 메타데이터만 추가하면 `RankingStore.draw()`가 그대로 무작위로 뽑는다.
enum GachaItem: String, CaseIterable, Identifiable {
    case flag
    case megaphone
    case converter

    var id: String { rawValue }

    /// 화면에 보일 이름
    var name: String {
        switch self {
        case .flag:      return "자동깃발"
        case .megaphone: return "확성기"
        case .converter: return "변환기"
        }
    }

    /// 대표 이모지
    var emoji: String {
        switch self {
        case .flag:      return "🚩"
        case .megaphone: return "📣"
        case .converter: return "🔄"
        }
    }

    /// 한 줄 설명
    var blurb: String {
        switch self {
        case .flag:      return "숫자칸 주변 지뢰에 자동으로 깃발을 꽂아요"
        case .megaphone: return "내 위치를 파트너에게 알려요 · ‘너에게 닿기를’ 전용"
        case .converter: return "발동 후 3초간 깃발로 찾은 지뢰를 황금지뢰로 바꿔요 · 한 판 1회·최대 5개"
        }
    }

    /// 한 판에 쓸 수 있는 최대 개수. 보유량이 더 많아도 새 판 티켓은 이 수까지만 채운다(보유 자체는 그대로).
    /// 게임 모델이 티켓을 채울 때 `min(보유량, perGameCap)`으로 잘라 쓴다. 밸런스 튜닝 포인트.
    /// (변환기 추가 시 `case .converter: return 1`을 함께 넣을 것.)
    var perGameCap: Int {
        switch self {
        case .flag:      return 3
        case .megaphone: return 2
        case .converter: return 1
        }
    }

    /// 뽑기 확률(%). 모든 아이템 합이 100이어야 한다. 현재는 균등 분포(2종 → 각 50%).
    /// `draw()`(실제 추첨)와 상점의 '획득 확률' 표기가 이 값을 함께 쓰므로 둘이 어긋나지 않는다.
    /// 확률을 조정하려면 여기서 case별 값을 바꾸면 추첨·표기가 동시에 반영된다.
    var drawPercent: Double {
        100.0 / Double(GachaItem.allCases.count)
    }

    /// 확률(`drawPercent`)에 비례해 아이템 1개를 무작위로 뽑는다.
    static func weightedRandom() -> GachaItem {
        let items = allCases
        let total = items.reduce(0.0) { $0 + $1.drawPercent }
        var r = Double.random(in: 0..<total)
        for item in items {
            if r < item.drawPercent { return item }
            r -= item.drawPercent
        }
        return items.last!
    }
}

// MARK: - 상점

/// 코인 상점 — 코인 잔액 확인 + 광고 보고 무료 코인 받기(하루 한도) + 코인 패키지 구매.
///
/// - 구매: StoreKit 인앱결제(`IAPStore`)로 처리한다(가격은 지역 통화 자동, 검증 후 코인 지급).
/// - 광고: 실제 AdMob 보상형 광고(`RewardedAdManager`)를 띄우고, 미준비 시 시뮬레이션(`RewardedAdView`)으로 폴백한다.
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
    /// 인앱결제 상품/구매 처리.
    @ObservedObject private var iap = IAPStore.shared
    /// 구매 진행 중인 상품 ID(중복 탭 방지·스피너 표시). 없으면 nil.
    @State private var purchasing: String?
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
                        oddsSection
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
        .onAppear {
            store.refreshDailyRewards()                       // 날짜가 지났으면 오늘 광고 횟수 리셋
            if iap.products.isEmpty { Task { await iap.loadProducts() } }   // 상품이 아직이면 다시 시도
        }
        // 보상형 광고(시뮬레이션) — 끝까지 보면 코인 지급.
        .fullScreenCover(isPresented: $showingAd) {
            RewardedAdView {
                showingAd = false
                if let reward = store.claimRewardedAd() {
                    showToast("🪙 +\(reward) 코인 받았어요!")
                }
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
                GoldenMineIcon(size: 38)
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
        // 가격은 StoreKit 상품의 지역 통화 표시값을 쓰고, 아직 못 불러왔으면 표기용 기본값으로 폴백한다.
        let product = iap.product(for: pack.id)
        let isPurchasing = (purchasing == pack.id)
        let priceText = product?.displayPrice ?? pack.price
        return Button {
            purchase(pack)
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
                        GoldenMineIcon(size: 14)
                        Text("\(pack.totalCoins.formatted()) 코인")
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
                Group {
                    if isPurchasing {
                        ProgressView().controlSize(.small).tint(.white)
                    } else {
                        Text(priceText)
                            .font(.system(size: 15, weight: .bold))
                            .foregroundColor(.white)
                    }
                }
                .padding(.horizontal, 14)
                .frame(minWidth: 74, minHeight: 38)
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
        .disabled(purchasing != nil)
        .opacity(purchasing != nil && !isPurchasing ? 0.6 : 1)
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

    // MARK: 획득 확률 (루트박스 확률 공개 — App Store 필수)

    /// 뽑기 아이템별 획득 확률을 구매(뽑기) 전에 공개한다. 값은 `GachaItem.drawPercent`(추첨과 동일 출처).
    private var oddsSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            sectionLabel("획득 확률", accent: gold)
            ForEach(GachaItem.allCases) { item in
                HStack(spacing: 10) {
                    Text(item.emoji).font(.system(size: 18))
                    Text(item.name)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundColor(Theme.textSecondary)
                    Spacer()
                    Text(Self.formatPercent(item.drawPercent))
                        .font(.system(size: 13, weight: .heavy, design: .rounded))
                        .foregroundColor(Theme.text)
                }
                .padding(.horizontal, 12).padding(.vertical, 8)
                .background(RoundedRectangle(cornerRadius: 10).fill(Theme.fill))
            }
            Text("아이템은 위 확률에 따라 무작위로 지급돼요.")
                .font(.system(size: 11))
                .foregroundColor(Theme.textTertiary)
        }
    }

    /// 확률 표시용 — 정수면 "50%", 소수면 "12.5%"처럼.
    private static func formatPercent(_ p: Double) -> String {
        p == p.rounded() ? "\(Int(p))%" : String(format: "%.1f%%", p)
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
        .animation(.snappy, value: [store.ownedFlags, store.ownedMegaphones, store.ownedConverters])
    }

    /// 아이템별 보유 수.
    private func owned(_ item: GachaItem) -> Int {
        switch item {
        case .flag:      return store.ownedFlags
        case .megaphone: return store.ownedMegaphones
        case .converter: return store.ownedConverters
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
        Text("결제는 App Store를 통해 안전하게 처리됩니다. 코인은 계정 연동 시 클라우드에 안전하게 보관돼요.")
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

    /// 코인 패키지를 StoreKit으로 구매한다. 결제·검증·지급은 `IAPStore`가 처리한다.
    /// 시스템 결제 시트가 직접 확인을 받으므로 별도 확인 알럿은 두지 않는다.
    private func purchase(_ pack: CoinPack) {
        Haptics.tap()
        guard let product = iap.product(for: pack.id) else {
            showToast("상품 정보를 불러오는 중이에요 · 잠시 후 다시 시도해 주세요")
            Task { await iap.loadProducts() }
            return
        }
        purchasing = pack.id
        Task {
            let result = await iap.purchase(product)
            purchasing = nil
            switch result {
            case .success(let coins):
                Haptics.notify(.success)
                showToast("🪙 \(coins.formatted()) 코인 충전 완료!")
            case .pending:
                showToast("승인 대기 중이에요 · 승인되면 코인이 지급돼요")
            case .cancelled:
                break
            case .failed(let msg):
                Haptics.notify(.error)
                showToast("결제 실패 · \(msg)")
            }
        }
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
    let id: String          // App Store Connect 상품 ID와 동일해야 한다. 예) "coins.handful"
    let emoji: String
    let title: String
    let coins: Int          // 기본 지급 코인
    let bonus: Int          // 보너스 코인(표시용 강조)
    let price: String       // 폴백 표시 가격(상품 미로딩 시). 실제 가격은 StoreKit product.displayPrice.
    let featured: Bool

    /// 실제로 지급되는 총 코인.
    var totalCoins: Int { coins + bonus }

    static let all: [CoinPack] = [
        CoinPack(id: "coins.handful", emoji: "🪙", title: "한 줌",
                 coins: 100, bonus: 0,   price: "₩1,100",  featured: false),
        CoinPack(id: "coins.pouch",   emoji: "💰", title: "주머니",
                 coins: 500, bonus: 50,  price: "₩3,300",  featured: false),
        CoinPack(id: "coins.sack",    emoji: "🎁", title: "한 자루",
                 coins: 1200, bonus: 200, price: "₩6,600",  featured: false),
        CoinPack(id: "coins.chest",   emoji: "🧰", title: "보물 상자",
                 coins: 3000, bonus: 800, price: "₩15,000", featured: true),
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
