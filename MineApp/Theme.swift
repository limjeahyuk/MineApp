import SwiftUI
import UIKit

/// 라이트/다크 적응형 색 팔레트.
/// 모든 색은 시스템 컬러 스킴(다크/라이트)에 따라 자동으로 바뀐다.
/// - 다크 값은 기존 디자인 그대로(앱이 원래 다크 전용이었음).
/// - 라이트 값은 같은 위계를 밝은 톤으로 뒤집은 것.
enum Theme {

    // MARK: - 배경 / 표면
    /// 화면 전체 배경 (가장 어두운/밝은 바탕)
    static let bg = dyn(dark: 0.085, light: 0.96)
    /// 시트·카드 배경
    static let surface = dyn(dark: 0.115, light: 1.0)
    /// 컨트롤 채움 (칩·버튼 바탕 등)
    static let fill = dyn(dark: 0.16, light: 0.90)
    /// 한 단계 밝은 채움 (강조된 칩·트랙 등)
    static let fillElevated = dyn(dark: 0.24, light: 0.84)
    /// 테두리·구분선
    static let border = dyn(dark: 0.34, light: 0.80)

    // MARK: - 텍스트
    /// 본문/제목 기본 텍스트
    static let text = dyn(dark: 0.96, light: 0.12)
    /// 보조 텍스트
    static let textSecondary = dyn(dark: 0.60, light: 0.40)
    /// 약한 텍스트(설명/placeholder)
    static let textTertiary = dyn(dark: 0.45, light: 0.55)

    // MARK: - 게임 보드(셀)
    /// 보드 프레임
    static let boardFrame = dyn(dark: 0.16, light: 0.78)
    /// 열린 칸 배경
    static let cellRevealed = dyn(dark: 0.13, light: 0.88)
    /// 열린 칸 테두리
    static let cellRevealedStroke = dyn(dark: 0.22, light: 0.74)
    /// 닫힌 칸 그라데이션(밝은 쪽 → 어두운 쪽)
    static let cellClosedTop = dyn(dark: 0.34, light: 0.82)
    static let cellClosedBottom = dyn(dark: 0.22, light: 0.70)
    /// 닫힌 칸 테두리
    static let cellClosedStroke = dyn(dark: 0.45, light: 0.62)
    /// 밟아 터진 지뢰 칸 배경
    static let cellExploded = rgb(dark: (0.55, 0.12, 0.12), light: (0.96, 0.62, 0.58))

    // MARK: - 동적 색 헬퍼
    /// 회색조 동적 색 (white: 값).
    static func dyn(dark: CGFloat, light: CGFloat) -> Color {
        Color(uiColor: UIColor { $0.userInterfaceStyle == .dark
            ? UIColor(white: dark, alpha: 1) : UIColor(white: light, alpha: 1) })
    }
    /// RGB 동적 색.
    static func rgb(dark: (CGFloat, CGFloat, CGFloat), light: (CGFloat, CGFloat, CGFloat)) -> Color {
        Color(uiColor: UIColor { $0.userInterfaceStyle == .dark
            ? UIColor(red: dark.0, green: dark.1, blue: dark.2, alpha: 1)
            : UIColor(red: light.0, green: light.1, blue: light.2, alpha: 1) })
    }
}

extension Color {
    /// 라이트/다크에 따라 다른 Color를 돌려주는 동적 색.
    /// 강조색(accent)을 라이트에서 살짝 진하게 쓰고 싶을 때 사용.
    init(dark: Color, light: Color) {
        self = Color(uiColor: UIColor { $0.userInterfaceStyle == .dark ? UIColor(dark) : UIColor(light) })
    }
}

// MARK: - 화면 테마 선택

/// 사용자가 환경설정에서 고를 수 있는 화면 테마.
/// - system: 기기(다크/라이트) 설정을 그대로 따른다(기본값).
/// - light / dark: 기기 설정과 무관하게 해당 모드로 고정한다.
enum ThemeMode: String, CaseIterable, Identifiable {
    case system, light, dark

    var id: String { rawValue }

    /// 설정 화면에 보일 이름
    var label: String {
        switch self {
        case .system: return "시스템"
        case .light:  return "라이트"
        case .dark:   return "다크"
        }
    }

    /// 설정 화면에 보일 아이콘
    var icon: String {
        switch self {
        case .system: return "iphone"
        case .light:  return "sun.max.fill"
        case .dark:   return "moon.fill"
        }
    }

    /// SwiftUI에 적용할 색 구성. system은 nil(기기 설정을 따름).
    var colorScheme: ColorScheme? {
        switch self {
        case .system: return nil
        case .light:  return .light
        case .dark:   return .dark
        }
    }
}

/// 선택한 화면 테마를 보관·반영하는 전역 상태.
/// - `mode`를 바꾸면 UserDefaults에 저장되어 다음 실행에도 유지된다.
/// - RootView가 `mode.colorScheme`을 `.preferredColorScheme`로 적용하므로
///   한 번 고르면 그 이후부터 앱 전체(시트 포함)가 그 테마로 고정된다.
@MainActor
final class ThemeManager: ObservableObject {
    static let shared = ThemeManager()

    @Published var mode: ThemeMode {
        didSet { UserDefaults.standard.set(mode.rawValue, forKey: Self.key) }
    }

    private static let key = "settings.themeMode"

    private init() {
        let raw = UserDefaults.standard.string(forKey: Self.key)
        mode = raw.flatMap(ThemeMode.init) ?? .system
    }
}
