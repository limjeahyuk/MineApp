import UIKit
#if canImport(GoogleMobileAds)
import GoogleMobileAds
#endif

/// 보상형 광고(AdMob) 관리자.
///
/// 흐름
///  - 앱 시작 시 `start()`로 SDK를 초기화하고 첫 광고를 미리 로드한다.
///  - 상점에서 `present(onReward:)`로 광고를 띄우고, 끝까지 보면 `onReward`가 호출된다.
///    (코인 지급은 호출부에서 `RankingStore.claimRewardedAd()`로 처리 — 하루 한도 규칙은 그대로)
///
/// 폴백
///  - GoogleMobileAds 패키지가 없으면(`canImport` 실패) 모든 메서드는 무동작/`false`를 반환한다.
///    이때 호출부(`ShopView`)는 기존 시뮬레이션 광고(`RewardedAdView`)로 자연스럽게 폴백한다.
///
/// 광고 ID (실제 적용됨)
///  - 앱 ID: `Info.plist`의 `GADApplicationIdentifier`(실제 ID).
///  - 광고 단위 ID: 개발(DEBUG)=테스트, 출시(Release)=실제(`liveAdUnitID`)로 자동 분기.
@MainActor
final class RewardedAdManager: NSObject {
    static let shared = RewardedAdManager()
    private override init() { super.init() }

    /// Google 공식 테스트 보상형 광고 단위 ID.
    /// 테스트 ID는 계정 승인 없이 항상 광고가 차고, 내 AdMob 계정에 무효 트래픽을 남기지 않는다.
    static let testAdUnitID = "ca-app-pub-3940256099942544/1712485313"

    /// 실제 보상형 광고 단위 ID(AdMob).
    static let liveAdUnitID = "ca-app-pub-9773018240020529/7768066534"

    /// 현재 사용할 광고 단위 ID.
    /// 개발(DEBUG)에선 테스트 광고를 써 계정 정지 위험(자기 광고 클릭 등)을 피하고,
    /// 출시(Release) 빌드에선 실제 광고를 쓴다.
    #if DEBUG
    var adUnitID = RewardedAdManager.testAdUnitID
    #else
    var adUnitID = RewardedAdManager.liveAdUnitID
    #endif

    #if canImport(GoogleMobileAds)
    private var rewardedAd: RewardedAd?
    private var isLoading = false
    private var loadedAt: Date?                       // 만료 판단용 (AdMob 보상형은 로드 후 ~1시간 유효)
    private var retryDelay: TimeInterval = 5          // 로드 실패 시 지수 백오프(5s→10s→…→최대 5분)

    /// 로드한 지 55분이 지나 만료로 취급해야 하는지. (만료 광고는 표시가 조용히 실패한다)
    private var isExpired: Bool {
        guard let loadedAt else { return false }
        return Date().timeIntervalSince(loadedAt) > 55 * 60
    }
    #endif

    /// 광고가 노출 준비됐는지.
    var isReady: Bool {
        #if canImport(GoogleMobileAds)
        return rewardedAd != nil && !isExpired
        #else
        return false
        #endif
    }

    /// SDK 초기화 + 첫 광고 미리 로드. `AppDelegate`에서 앱 시작 시 한 번 호출한다.
    func start() {
        #if canImport(GoogleMobileAds)
        print("[AdDiag] start(): SDK 초기화 시작")
        MobileAds.shared.start { [weak self] status in
            let adapters = status.adapterStatusesByClassName
            for (name, s) in adapters {
                print("[AdDiag] adapter \(name): state=\(s.state.rawValue) \(s.description)")
            }
            print("[AdDiag] start(): SDK 초기화 완료(adapters=\(adapters.count)) → 첫 광고 로드")
            Task { @MainActor in self?.load() }
        }
        #endif
    }

    /// 다음 노출을 위해 광고를 미리 로드한다(이미 있거나 로딩 중이면 무시).
    /// 실패하면 지수 백오프로 자동 재시도한다 — 노필·네트워크 오류가 나도 결국 준비되도록.
    func load() {
        #if canImport(GoogleMobileAds)
        // 만료된 광고는 버리고 새로 받는다.
        if rewardedAd != nil, isExpired {
            print("[AdDiag] load(): 보유 광고 만료(55분 경과) → 폐기 후 재로드")
            rewardedAd = nil
            loadedAt = nil
        }
        guard rewardedAd == nil, !isLoading else { return }
        isLoading = true
        Task { @MainActor in
            do {
                print("[AdDiag] load(): 광고 요청 시작 unit=\(adUnitID)")
                rewardedAd = try await RewardedAd.load(with: adUnitID, request: Request())
                loadedAt = Date()
                retryDelay = 5   // 성공 → 백오프 초기화
                print("[AdDiag] load(): 광고 로드 성공 ✅")
            } catch {
                let delay = retryDelay
                retryDelay = min(retryDelay * 2, 300)
                print("[AdDiag] load(): 광고 로드 실패 ❌ \(error.localizedDescription) → \(Int(delay))초 후 재시도")
                Task { @MainActor [weak self] in
                    try? await Task.sleep(for: .seconds(delay))
                    self?.load()
                }
            }
            isLoading = false
        }
        #endif
    }

    /// 준비된 보상형 광고를 띄운다.
    /// - Parameter onReward: 사용자가 끝까지 시청해 보상 조건을 충족했을 때 1회 호출.
    /// - Returns: 실제로 광고를 띄웠으면 `true`, 준비가 안 됐으면 `false`(호출부에서 폴백).
    @discardableResult
    func present(onReward: @escaping () -> Void) -> Bool {
        #if canImport(GoogleMobileAds)
        guard let ad = rewardedAd else {
            print("[AdDiag] present(): 광고 미준비(rewardedAd=nil) → 재로드 킥 + 폴백(false)")
            load()   // 다음 시도를 위해 즉시 재로드
            return false
        }
        if isExpired {
            print("[AdDiag] present(): 보유 광고 만료 → 폐기·재로드 + 폴백(false)")
            rewardedAd = nil
            loadedAt = nil
            load()
            return false
        }
        guard let rootVC = Self.rootViewController else {
            print("[AdDiag] present(): rootViewController 못 찾음 → 폴백(false)")
            return false
        }
        print("[AdDiag] present(): 광고 표시 시도 rootVC=\(type(of: rootVC)) alreadyPresenting=\(rootVC.presentedViewController != nil)")
        rewardedAd = nil   // 1회용 — 소비
        ad.fullScreenContentDelegate = self   // 표시 성공/실패를 로그로 추적
        ad.present(from: rootVC) {
            // adReward에 지급 단위/수량이 들어오지만, 코인 지급은 앱 내부 규칙을 따른다.
            print("[AdDiag] present(): 보상 콜백 호출됨(끝까지 시청) ✅")
            onReward()
        }
        return true
        #else
        return false
        #endif
    }

    /// 전면 광고를 띄울 최상위 ViewController(현재 활성 키 윈도우 기준).
    ///
    /// 상점(`ShopView`)은 홈에서 `.sheet`로 떠 있으므로, 윈도우의 `rootViewController`는
    /// "이미 시트를 띄우는 중"인 상태다. 그 위에 광고를 다시 present하면 iOS가 막아
    /// (그리고 delegate가 없으면 조용히) 실패한다. 따라서 `presentedViewController` 체인을
    /// 끝까지 타고 올라가 **현재 화면에 실제로 보이는 최상위 VC**를 반환한다.
    private static var rootViewController: UIViewController? {
        let scene = UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .first { $0.activationState == .foregroundActive }
        // 키 윈도우가 일시적으로 안 잡히는 순간을 대비해 첫 윈도우로 폴백.
        let keyWindow = scene?.windows.first { $0.isKeyWindow } ?? scene?.windows.first
        var top = keyWindow?.rootViewController
        while let presented = top?.presentedViewController {
            top = presented
        }
        return top
    }
}

#if canImport(GoogleMobileAds)
/// 전체화면 광고의 표시 생애주기 추적.
/// delegate가 없으면 표시 실패가 에러 한 줄 없이 묻히므로, 진단·다음 광고 재로딩을 위해 둔다.
extension RewardedAdManager: FullScreenContentDelegate {
    /// 광고가 실제로 화면에 떴다. (여기까지 왔는데 화면이 비면 렌더링 문제)
    func adWillPresentFullScreenContent(_ ad: FullScreenPresentingAd) {
        print("[AdDiag] delegate: 광고가 화면에 떴음 ✅ (adWillPresent)")
    }

    /// 표시 자체가 실패. 사유(error)가 핵심 단서.
    func ad(_ ad: FullScreenPresentingAd, didFailToPresentFullScreenContentWithError error: Error) {
        print("[AdDiag] delegate: 표시 실패 ❌ \(error.localizedDescription)")
        load()   // 다음 기회를 위해 새 광고 준비
    }

    /// 광고가 닫혔다 → 다음 노출용 광고를 미리 로드.
    func adDidDismissFullScreenContent(_ ad: FullScreenPresentingAd) {
        print("[AdDiag] delegate: 광고 닫힘 → 다음 광고 로드")
        load()
    }
}
#endif
