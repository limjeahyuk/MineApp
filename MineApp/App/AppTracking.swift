import Foundation
#if canImport(AppTrackingTransparency)
import AppTrackingTransparency
#endif

/// 앱 추적 투명성(ATT) — 맞춤형 광고용 광고 식별자(IDFA) 사용 동의 요청.
///
/// 시스템 프롬프트는 앱이 **포그라운드 활성** 상태일 때만 표시되므로, 앱이 처음 활성화된 뒤
/// (RootView의 `.task`)에서 호출한다. 동의 결과를 받은 다음 광고 SDK를 시작하면
/// 첫 광고부터 사용자의 선택(맞춤형/비맞춤형)이 반영된다.
///
/// 안내 문구는 `Info.plist`의 `NSUserTrackingUsageDescription`을 사용한다.
enum AppTracking {
    /// 아직 결정 전이면 ATT 권한을 요청한다(이미 허용/거부됐으면 아무것도 하지 않음).
    static func requestIfNeeded() async {
        #if canImport(AppTrackingTransparency)
        guard ATTrackingManager.trackingAuthorizationStatus == .notDetermined else { return }
        _ = await ATTrackingManager.requestTrackingAuthorization()
        #endif
    }
}
