import SwiftUI
import UIKit

import FirebaseCore
#if canImport(GoogleSignIn)
import GoogleSignIn
#endif
#if canImport(FirebaseAuth)
import FirebaseAuth
#endif


/// 화면 방향 제어용 — ContentView가 난이도에 따라 orientationLock을 갱신한다.
/// (최고급은 세로 기본 + 가로 허용, 그 외는 세로 고정)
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
        // Game Center 로그인 — 인증 UI가 필요하면 자동 표시. 자체 랭킹과 병행 동작한다.
        Task { @MainActor in GameCenterService.shared.authenticate() }
        // 보상형 광고 SDK는 ATT 동의 결과를 반영하기 위해 앱 활성화 후(RootView의 .task)에서 시작한다.
        return true
    }
}

/// 큰 판(최고급)용 방향 — 세로를 기본으로 하되 사용자가 돌리면 가로도 되도록 둘 다 허용한다.
/// (예전의 단방향 .landscapeRight 잠금을 대체. 보드는 확대·드래그가 있어 세로에서도 탐색 가능)
let bigBoardOrientations: UIInterfaceOrientationMask = [.portrait, .landscapeLeft, .landscapeRight]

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
            Group {
                // 검증용: 한 기기에서 "너에게 닿기를" 호스트+게스트를 동시에 띄워
                // 서로 다른 곳에서 시작하는지·만나는지 확인하는 로컬 시뮬.
                if CommandLine.arguments.contains("--touchsim") {
                    TouchCoopSimView()
                // 데모/검증용: 실행 인자로 바로 보물찾기 온라인 랜덤 매칭에 진입(시뮬 2대 시연).
                } else if CommandLine.arguments.contains("--treasurerace") {
                    TreasureMultiplayerView(entry: .quick, onClose: {})
                } else {
                    RootView()
                        .task {
                            // 맞춤형 광고용 추적 동의(ATT)를 먼저 받고, 그 결과를 반영해 광고 SDK를 시작한다.
                            await AppTracking.requestIfNeeded()
                            RewardedAdManager.shared.start()
                        }
                }
            }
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
                // 외부 URL 처리: ① Google 로그인 OAuth 콜백, ② 방 초대 딥링크(mineapp://)
                .onOpenURL { url in
                    #if canImport(GoogleSignIn)
                    if GIDSignIn.sharedInstance.handle(url) { return }
                    #endif
                    DeepLinkRouter.shared.handle(url)
                }
        }
    }
}
