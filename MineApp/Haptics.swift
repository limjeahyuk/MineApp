import UIKit

/// 가벼운 햅틱 피드백 모음 (iPhone 조작감용)
enum Haptics {
    /// 환경설정에서 끌 수 있는 햅틱 on/off (기본 켜짐)
    static var isEnabled: Bool {
        get { UserDefaults.standard.object(forKey: "settings.haptics") as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: "settings.haptics") }
    }

    /// 깃발 토글 등 가벼운 탭 피드백
    static func tap() {
        guard isEnabled else { return }
        let generator = UIImpactFeedbackGenerator(style: .light)
        generator.impactOccurred()
    }

    /// 승리/패배 등 결과 알림 피드백
    static func notify(_ type: UINotificationFeedbackGenerator.FeedbackType) {
        guard isEnabled else { return }
        let generator = UINotificationFeedbackGenerator()
        generator.notificationOccurred(type)
    }
}
