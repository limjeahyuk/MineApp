import UIKit

/// 가벼운 햅틱 피드백 모음 (iPhone 조작감용)
enum Haptics {
    /// 환경설정에서 끌 수 있는 햅틱 on/off (기본 켜짐) — 칸 열기·결과 등 공용 피드백
    static var isEnabled: Bool {
        get { UserDefaults.standard.object(forKey: "settings.haptics") as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: "settings.haptics") }
    }

    /// 깃발을 꽂을 때만 따로 끄고 켜는 진동 (기본 꺼짐). 공용 햅틱과 독립적으로 동작한다.
    static var isFlagEnabled: Bool {
        get { UserDefaults.standard.object(forKey: "settings.flagHaptics") as? Bool ?? false }
        set { UserDefaults.standard.set(newValue, forKey: "settings.flagHaptics") }
    }

    /// 일반 탭 피드백 (공용 토글로 제어)
    static func tap() {
        guard isEnabled else { return }
        let generator = UIImpactFeedbackGenerator(style: .light)
        generator.impactOccurred()
    }

    /// 깃발 토글 시 피드백 (깃발 전용 토글로 제어, 기본 꺼짐)
    static func flagTap() {
        guard isFlagEnabled else { return }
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
