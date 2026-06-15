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
                .frame(minWidth: 320, minHeight: 460)
        }
        .defaultSize(width: 380, height: 520)
        .commands {
            // 기본 "New"(⌘N) 메뉴 제거 — 게임에는 불필요
            CommandGroup(replacing: .newItem) {}
        }
    }
}
