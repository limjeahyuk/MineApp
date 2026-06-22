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
/// 출시 전 할 일
///  - `adUnitID`를 실제 AdMob 보상형 광고 단위 ID로 교체.
///  - `Info.plist`의 `GADApplicationIdentifier`를 실제 앱 ID로 교체.
@MainActor
final class RewardedAdManager {
    static let shared = RewardedAdManager()
    private init() {}

    /// Google 공식 테스트 보상형 광고 단위 ID.
    /// 테스트 ID는 계정 승인 없이 항상 광고가 차므로 바로 동작 확인이 가능하다.
    static let testAdUnitID = "ca-app-pub-3940256099942544/1712485313"

    /// 현재 사용할 광고 단위 ID. 실제 ID가 생기면 여기만 바꾸면 된다.
    var adUnitID = RewardedAdManager.testAdUnitID

    #if canImport(GoogleMobileAds)
    private var rewardedAd: RewardedAd?
    private var isLoading = false
    #endif

    /// 광고가 노출 준비됐는지.
    var isReady: Bool {
        #if canImport(GoogleMobileAds)
        return rewardedAd != nil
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
    func load() {
        #if canImport(GoogleMobileAds)
        guard rewardedAd == nil, !isLoading else { return }
        isLoading = true
        Task { @MainActor in
            do {
                print("[AdDiag] load(): 광고 요청 시작 unit=\(adUnitID)")
                rewardedAd = try await RewardedAd.load(with: adUnitID, request: Request())
                print("[AdDiag] load(): 광고 로드 성공 ✅")
            } catch {
                print("[AdDiag] load(): 광고 로드 실패 ❌ \(error.localizedDescription)")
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
        guard let ad = rewardedAd, let rootVC = Self.rootViewController else { return false }
        rewardedAd = nil   // 1회용 — 소비
        ad.present(from: rootVC) {
            // adReward에 지급 단위/수량이 들어오지만, 코인 지급은 앱 내부 규칙을 따른다.
            onReward()
        }
        load()             // 다음 광고 미리 로드
        return true
        #else
        return false
        #endif
    }

    /// 전면 광고를 띄울 최상위 ViewController(현재 활성 키 윈도우 기준).
    private static var rootViewController: UIViewController? {
        UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .first { $0.activationState == .foregroundActive }?
            .windows.first { $0.isKeyWindow }?
            .rootViewController
    }
}
