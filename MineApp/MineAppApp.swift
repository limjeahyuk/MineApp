import SwiftUI

@main
struct MineAppApp: App {
    init() {
        if CommandLine.arguments.contains("--selftest") {
            MainActor.assumeIsolated { SelfTest.run() }   // 검증 후 exit()
        }
    }

    var body: some Scene {
        WindowGroup {
            ContentView()
                .preferredColorScheme(.dark)   // 전체 다크 테마 강제
        }
    }
}
