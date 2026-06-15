import SwiftUI

@main
struct MineAppApp: App {
    var body: some Scene {
        WindowGroup {
            ContentView()
                .fixedSize()
        }
        .windowResizability(.contentSize)
        .commands {
            // 기본 "New"(⌘N) 메뉴 제거 — 게임에는 불필요
            CommandGroup(replacing: .newItem) {}
        }
    }
}
