import SwiftUI
import UIKit
#if canImport(FirebaseCore)
import FirebaseCore
#endif

/// 화면 방향 제어용 — ContentView가 난이도에 따라 orientationLock을 갱신한다.
/// (최고급은 가로, 그 외는 세로)
final class AppDelegate: NSObject, UIApplicationDelegate {
    static var orientationLock: UIInterfaceOrientationMask = .portrait
    func application(_ application: UIApplication,
                     supportedInterfaceOrientationsFor window: UIWindow?) -> UIInterfaceOrientationMask {
        AppDelegate.orientationLock
    }
}

/// 인터페이스 방향을 갱신한다 (혼자·대전·멀티 공용). 앱이 두 방향을 허용하므로 잠금 변경 + 요청으로 회전한다.
@MainActor func setAppOrientation(_ mask: UIInterfaceOrientationMask) {
    AppDelegate.orientationLock = mask
    // SwiftUI 업데이트 사이클 밖에서 요청해야 반영된다.
    DispatchQueue.main.async {
        guard let scene = UIApplication.shared.connectedScenes
            .first(where: { $0.activationState == .foregroundActive }) as? UIWindowScene else { return }
        scene.requestGeometryUpdate(.iOS(interfaceOrientations: mask))
        let vc = scene.windows.first(where: { $0.isKeyWindow })?.rootViewController
            ?? scene.windows.first?.rootViewController
        vc?.setNeedsUpdateOfSupportedInterfaceOrientations()
    }
}

@main
struct MineAppApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) var appDelegate
    init() {
        if CommandLine.arguments.contains("--selftest") {
            MainActor.assumeIsolated { SelfTest.run() }   // 검증 후 exit()
        }
        #if canImport(FirebaseCore)
        FirebaseApp.configure()   // GoogleService-Info.plist 필요 (셋업 후 자동 활성화)
        #endif
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .preferredColorScheme(.dark)   // 전체 다크 테마 강제
        }
    }
}
