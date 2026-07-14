import SwiftUI

// MARK: - 뽑기 아이템

/// 뽑기로 얻을 수 있는 아이템. 풀에 case와 메타데이터만 추가하면 `RankingStore.draw()`가 그대로 무작위로 뽑는다.
enum GachaItem: String, CaseIterable, Identifiable {
    case flag
    case megaphone
    case radar

    var id: String { rawValue }

    /// 화면에 보일 이름
    var name: String {
        switch self {
        case .flag:      return "자동깃발"
        case .megaphone: return "확성기"
        case .radar:     return "레이더"
        }
    }

    /// 대표 이모지
    var emoji: String {
        switch self {
        case .flag:      return "🚩"
        case .megaphone: return "📣"
        case .radar:     return "📡"
        }
    }

    /// 한 줄 설명
    var blurb: String {
        switch self {
        case .flag:      return "숫자칸 주변 지뢰에 자동으로 깃발을 꽂아요"
        case .megaphone: return "내 위치를 파트너에게 알려요 · ‘너에게 닿기를’ 전용"
        case .radar:     return "남은 숫자칸을 랜덤으로 3칸 열어요 · 솔로·대전 전용"
        }
    }

    /// 한 판에 쓸 수 있는 최대 개수. 보유량이 더 많아도 새 판 티켓은 이 수까지만 채운다(보유 자체는 그대로).
    /// 게임 모델이 티켓을 채울 때 `min(보유량, perGameCap)`으로 잘라 쓴다. 밸런스 튜닝 포인트.
    /// (레이더는 난이도별 상한 `Difficulty.radarCap`을 쓰므로 여기 값은 표시/보조용 최댓값이다.)
    var perGameCap: Int {
        switch self {
        case .flag:      return 3
        case .megaphone: return 2
        case .radar:     return 3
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

/// x3 뽑기 결과 — 슬롯에 보여줄 3릴 결과와 잭팟(3개 일치) 여부.
struct TripleDrawResult {
    /// 슬롯 3칸에 멈춰 보여줄 아이템(왼→오).
    let reels: [GachaItem]
    /// 3개가 모두 같음 → 모든 아이템을 3개씩 추가 지급(히든 보상).
    let jackpot: Bool
}

// MARK: - 상점

/// 코인 상점 — 코인 잔액 확인 + 광고 보고 무료 코인 받기(하루 한도) + 코인으로 아이템 뽑기.
///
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
    /// 하단에 잠깐 떴다 사라지는 안내(보상/충전/획득 결과).
    @State private var toast: String?

    /// 가장 최근에 뽑은 아이템(결과 카드에 보여준다). 아직 안 뽑았으면 nil.
    @State private var lastDrawn: GachaItem?
    /// 결과가 '팡' 튀는 연출용 스케일 트리거.
    @State private var pop = false
    /// 코인이 모자랄 때 카드가 살짝 흔들리는 연출.
    @State private var nope = false

    // MARK: x3 슬롯 뽑기 상태
    /// x3 결과(슬롯)를 보여주는 중. false면 기존 단일 결과 카드를 쓴다.
    @State private var tripleActive = false
    /// 슬롯이 도는 중 — 도는 동안 두 뽑기 버튼을 잠근다.
    @State private var spinning = false
    /// 각 릴에 지금 보이는 아이템(스핀 중엔 빠르게 바뀌고, 멈추면 결과로 고정).
    @State private var reelItems: [GachaItem] = [.flag, .flag, .flag]
    /// 각 릴이 멈췄는지(왼쪽부터 순차 정지).
    @State private var reelLanded = [false, false, false]
    /// 이번 x3 결과(잭팟 여부·캡션 표시용). 아직 안 돌렸으면 nil.
    @State private var tripleResult: TripleDrawResult?
    /// 잭팟 연출 on/off(3개 일치 시 카드가 번쩍이고 배너가 뜬다).
    @State private var jackpotGlow = false
    /// 슬롯 구동 태스크 — 뷰가 사라지면 취소한다(아이템은 이미 지급돼 손실 없음).
    @State private var spinTask: Task<Void, Never>?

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
                        drawButtons
                        oddsSection
                        inventory
                        earnHint
                    case .coins:
                        freeCoinsSection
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
            RewardedAdManager.shared.load()                   // 광고 미리 준비(만료·이전 실패 대비) — 버튼 누를 때쯤 차 있도록
        }
        .onDisappear { spinTask?.cancel(); spinning = false }   // 슬롯 도는 중 닫혀도 안전하게 정리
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

    // MARK: 아이템 뽑기 — 결과 카드 (단일: 🎰/아이템, x3: 슬롯 3릴)

    private var resultCard: some View {
        Group {
            if tripleActive { tripleResultCard } else { singleResultCard }
        }
        .rotationEffect(.degrees(nope ? 4 : 0))   // 코인 부족 시 살짝 흔들기
    }

    /// 단일 뽑기 카드 — 뽑기 전엔 🎰, 뽑은 뒤엔 아이템.
    private var singleResultCard: some View {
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

    /// x3 슬롯 카드 — 3릴이 돌다 순차로 멈춘다. 3개 일치(잭팟)면 카드가 번쩍이고 배너가 뜬다.
    private var tripleResultCard: some View {
        VStack(spacing: 12) {
            ZStack {
                RoundedRectangle(cornerRadius: 24)
                    .fill(LinearGradient(colors: [gold.opacity(jackpotGlow ? 0.45 : 0.22), gold.opacity(0.06)],
                                         startPoint: .top, endPoint: .bottom))
                    .overlay(RoundedRectangle(cornerRadius: 24)
                        .stroke(gold.opacity(jackpotGlow ? 0.95 : 0.45), lineWidth: jackpotGlow ? 2.5 : 1.5))
                    .shadow(color: gold.opacity(jackpotGlow ? 0.5 : 0.25), radius: jackpotGlow ? 26 : 18, y: 6)
                    .frame(height: 196)

                HStack(spacing: 12) {
                    ForEach(0..<3, id: \.self) { reelCell($0) }
                }
                .padding(.horizontal, 18)

                if jackpotGlow {
                    Text("✨ 잭팟 ✨")
                        .font(.system(size: 22, weight: .heavy, design: .rounded))
                        .foregroundColor(.black)
                        .padding(.horizontal, 16).padding(.vertical, 7)
                        .background(Capsule().fill(gold))
                        .shadow(color: gold.opacity(0.6), radius: 12, y: 3)
                        .offset(y: -74)
                        .transition(.scale.combined(with: .opacity))
                }
            }
            Text(tripleHeadline)
                .font(.system(size: 18, weight: .bold))
                .foregroundColor(Theme.text)
            Text(tripleBlurb)
                .font(.system(size: 13, weight: .medium))
                .foregroundColor(jackpotGlow ? gold : Theme.textSecondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    /// 슬롯 릴 한 칸 — 멈추면(landed) 금색 테두리로 강조하고 살짝 커진다.
    private func reelCell(_ i: Int) -> some View {
        let landed = reelLanded[i]
        return Text(reelItems[i].emoji)
            .font(.system(size: 50))
            .frame(width: 78, height: 108)
            .background(RoundedRectangle(cornerRadius: 14).fill(Color.black.opacity(0.10)))
            .overlay(RoundedRectangle(cornerRadius: 14)
                .stroke(landed ? gold : Theme.border.opacity(0.4), lineWidth: landed ? 2.5 : 1))
            .scaleEffect(landed ? 1.0 : 0.9)
            .opacity(landed ? 1 : 0.8)
            .animation(.spring(response: 0.25, dampingFraction: 0.55), value: landed)
    }

    /// 슬롯 카드 제목 — 도는 중/잭팟/일반에 따라 달라진다.
    private var tripleHeadline: String {
        if spinning { return "두근두근…" }
        guard let r = tripleResult else { return "×3 뽑기" }
        return r.jackpot ? "잭팟! 🎉" : "획득 완료!"
    }

    /// 슬롯 카드 설명 — 결과를 한 줄로 요약한다.
    private var tripleBlurb: String {
        if spinning { return "슬롯 3개가 모두 같으면 잭팟!" }
        guard let r = tripleResult else { return "" }
        if r.jackpot { return "모든 아이템을 3개씩 받았어요!" }
        let names = r.reels.map { "\($0.emoji) \($0.name)" }.joined(separator: " · ")
        return "\(names) 획득!"
    }

    // MARK: 뽑기 버튼 — 1회 / x3(슬롯)

    private var drawButtons: some View {
        HStack(spacing: 12) {
            drawButton(title: "뽑기", cost: RankingStore.drawCost,
                       enabled: store.canDraw, primary: false) { performDraw() }
            drawButton(title: "×3 뽑기", cost: RankingStore.tripleDrawCost,
                       enabled: store.canDrawTriple, primary: true) { performTripleDraw() }
        }
        .opacity(spinning ? 0.6 : 1)
    }

    /// 뽑기 버튼 하나(가로 절반). primary면 x3용으로 더 진한 금색 + '잭팟 찬스' 배지.
    private func drawButton(title: String, cost: Int, enabled: Bool, primary: Bool,
                            action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 3) {
                Text(title).font(.system(size: 17, weight: .heavy))
                HStack(spacing: 4) {
                    GoldenMineIcon(size: 13)
                    Text("\(cost)").font(.system(size: 13, weight: .semibold)).opacity(0.95)
                }
            }
            .foregroundColor(enabled ? .white : Theme.textTertiary)
            .frame(maxWidth: .infinity).frame(height: 60)
            .background(
                RoundedRectangle(cornerRadius: 16)
                    .fill(enabled
                          ? AnyShapeStyle(LinearGradient(
                                colors: primary ? [gold, Color(red: 0.93, green: 0.60, blue: 0.16)]
                                                : [gold, gold.opacity(0.82)],
                                startPoint: .top, endPoint: .bottom))
                          : AnyShapeStyle(Theme.fill))
                    .shadow(color: enabled ? gold.opacity(0.4) : .clear, radius: 10, y: 5)
            )
            .overlay(alignment: .top) {
                if primary {
                    Text("잭팟 찬스")
                        .font(.system(size: 9, weight: .heavy))
                        .foregroundColor(.black)
                        .padding(.horizontal, 7).padding(.vertical, 2)
                        .background(Capsule().fill(.white))
                        .shadow(color: .black.opacity(0.15), radius: 2, y: 1)
                        .offset(y: -7)
                }
            }
        }
        .buttonStyle(.plain)
        .disabled(!enabled || spinning)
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
            Text("×3 뽑기는 위 확률로 3번 뽑아요. 슬롯 3개가 모두 같으면 잭팟! 모든 아이템을 3개씩 드려요.")
                .font(.system(size: 11, weight: .semibold))
                .foregroundColor(gold)
                .fixedSize(horizontal: false, vertical: true)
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
        .animation(.snappy, value: [store.ownedFlags, store.ownedMegaphones, store.ownedRadars])
    }

    /// 아이템별 보유 수.
    private func owned(_ item: GachaItem) -> Int {
        switch item {
        case .flag:      return store.ownedFlags
        case .megaphone: return store.ownedMegaphones
        case .radar:     return store.ownedRadars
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
        Text("코인은 계정 연동 시 클라우드에 안전하게 보관돼요.")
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

    /// 코인을 써서 아이템을 1개 뽑는다. 코인 차감·지급은 `RankingStore.draw()`가 담당한다.
    private func performDraw() {
        guard !spinning else { return }
        guard let item = store.draw() else { coinShortFeedback(); return }
        Haptics.notify(.success)
        tripleActive = false   // 단일 결과 카드로 전환
        lastDrawn = item
        pop = false
        withAnimation(.spring(response: 0.4, dampingFraction: 0.5)) { pop = true }
        showToast("\(item.emoji) \(item.name) 획득!")
    }

    /// x3 뽑기 — 코인 3배를 차감해 3개를 뽑고(`RankingStore.drawTriple()`), 슬롯 연출을 시작한다.
    /// 코인·아이템 정산은 시작 시점에 끝나므로, 연출 도중 화면을 닫아도 손실이 없다.
    private func performTripleDraw() {
        guard !spinning else { return }
        guard let result = store.drawTriple() else { coinShortFeedback(); return }
        Haptics.tap()
        tripleActive = true
        tripleResult = result
        jackpotGlow = false
        reelLanded = [false, false, false]
        let all = GachaItem.allCases
        reelItems = (0..<3).map { all[$0 % all.count] }   // 릴마다 다른 시작점(엇갈려 돌게)
        spinning = true
        spinTask?.cancel()
        spinTask = Task { await runReels(result) }
    }

    /// 슬롯 3릴을 빠르게 굴리다 0.9 / 1.4 / 1.9초에 왼쪽부터 순차로 멈춘다.
    /// 멈춘 릴은 미리 정해진 결과(`result.reels`)로 고정된다.
    @MainActor
    private func runReels(_ result: TripleDrawResult) async {
        let landAt = [0.9, 1.4, 1.9]
        let startedAt = Date()
        while reelLanded.contains(false) {
            if Task.isCancelled { return }
            let elapsed = Date().timeIntervalSince(startedAt)
            for i in 0..<3 where !reelLanded[i] {
                if elapsed >= landAt[i] {
                    reelLanded[i] = true
                    reelItems[i] = result.reels[i]
                    Haptics.tap()                       // 착! 멈추는 손맛
                } else {
                    // 다음 아이템으로 한 칸 굴린다(엇갈린 시작점 덕분에 릴마다 다르게 보임).
                    let all = GachaItem.allCases
                    if let idx = all.firstIndex(of: reelItems[i]) {
                        reelItems[i] = all[(idx + 1) % all.count]
                    }
                }
            }
            try? await Task.sleep(nanoseconds: 80_000_000)   // 0.08초 간격
        }
        finishTriple(result)
    }

    /// 슬롯이 모두 멈춘 뒤 — 잭팟이면 번쩍 연출, 아니면 획득 토스트.
    private func finishTriple(_ result: TripleDrawResult) {
        spinning = false
        Haptics.notify(.success)
        if result.jackpot {
            withAnimation(.spring(response: 0.45, dampingFraction: 0.6)) { jackpotGlow = true }
            showToast("🎉 잭팟! 모든 아이템 3개씩 획득!")
        } else {
            showToast("\(result.reels.map(\.emoji).joined(separator: " ")) 획득!")
        }
    }

    /// 코인이 부족할 때 — 가볍게 흔들고 햅틱으로 알린다(단일·x3 공용).
    private func coinShortFeedback() {
        Haptics.tap()
        withAnimation(.easeInOut(duration: 0.08).repeatCount(3, autoreverses: true)) { nope = true }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { nope = false }
    }

    /// 하단 토스트를 잠깐 띄웠다 자동으로 내린다.
    private func showToast(_ msg: String) {
        toast = msg
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.8) {
            if toast == msg { toast = nil }
        }
    }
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

    /// 하단: 시청 중엔 진행바, 끝나면 별도 버튼 없이 자동으로 보상을 지급한다.
    private var bottomBar: some View {
        VStack(spacing: 12) {
            ProgressView(value: Double(duration - secondsLeft), total: Double(duration))
                .tint(gold)
            HStack(spacing: 6) {
                if finished {
                    Image(systemName: "checkmark.circle.fill").foregroundColor(gold)
                }
                Text(finished
                     ? "+\(RankingStore.adRewardCoins) 코인을 지급했어요!"
                     : "광고를 끝까지 보면 코인을 받아요")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundColor(.white.opacity(0.7))
            }
            Text("실제 광고는 출시 버전에서 표시됩니다")
                .font(.system(size: 10, weight: .medium))
                .foregroundColor(.white.opacity(0.4))
        }
    }

    /// 1초씩 카운트다운 → 끝나면 추가 버튼 없이 바로 보상을 지급하고 닫는다.
    /// 실제 AdMob 보상형 광고도 끝까지 보면 보상 콜백이 자동 호출되므로, 동작을 맞춰 둔다.
    private func runCountdown() async {
        for s in stride(from: duration, through: 1, by: -1) {
            secondsLeft = s
            try? await Task.sleep(nanoseconds: 1_000_000_000)
        }
        secondsLeft = 0
        withAnimation { finished = true }
        onReward()   // 끝까지 봤으니 곧바로 보상 지급 + 닫기(버튼 누를 필요 없음)
    }
}
