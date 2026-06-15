import SwiftUI
#if canImport(FirebaseCore)
import FirebaseCore
#endif

@main
struct MineAppApp: App {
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
            ContentView()
                .preferredColorScheme(.dark)   // 전체 다크 테마 강제
        }
    }
}
