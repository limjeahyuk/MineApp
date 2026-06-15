import UIKit

/// 가벼운 햅틱 피드백 모음 (iPhone 조작감용)
enum Haptics {
    /// 깃발 토글 등 가벼운 탭 피드백
    static func tap() {
        let generator = UIImpactFeedbackGenerator(style: .light)
        generator.impactOccurred()
    }

    /// 승리/패배 등 결과 알림 피드백
    static func notify(_ type: UINotificationFeedbackGenerator.FeedbackType) {
        let generator = UINotificationFeedbackGenerator()
        generator.notificationOccurred(type)
    }
}
