import SwiftUI
import UIKit

import FirebaseCore
#if canImport(FirebaseAuth)
import FirebaseAuth
#endif


/// 화면 방향 제어용 — ContentView가 난이도에 따라 orientationLock을 갱신한다.
/// (최고급은 가로, 그 외는 세로)
final class AppDelegate: NSObject, UIApplicationDelegate {
    static var orientationLock: UIInterfaceOrientationMask = .portrait
    func application(_ application: UIApplication,
                     supportedInterfaceOrientationsFor window: UIWindow?) -> UIInterfaceOrientationMask {
        AppDelegate.orientationLock
    }
    
    func application(_ application: UIApplication, didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey : Any]? = nil) -> Bool {
        FirebaseApp.configure()
        // 익명 인증: 사용자에겐 보이지 않는 백그라운드 토큰 발급.
        // 보안 규칙이 auth != null 을 요구하므로 매칭 전에 미리 로그인해 둔다.
        #if canImport(FirebaseAuth)
        if Auth.auth().currentUser == nil {
            Auth.auth().signInAnonymously()
        }
        #endif
        return true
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
        // FirebaseApp.configure()는 AppDelegate.didFinishLaunchingWithOptions에서 한 번만 호출한다.
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .task {
                    // 실제 Firestore 매칭 통합 테스트 (Firebase 설정 이후 실행)
                    #if canImport(FirebaseFirestore)
                    if CommandLine.arguments.contains("--matchtest") {
                        await MatchSelfTest.run()
                    }
                    // 랭킹(scores) 보안 규칙 검증
                    if CommandLine.arguments.contains("--rankingtest") {
                        await RankingSelfTest.run()
                    }
                    #endif
                }
        }
    }
}
