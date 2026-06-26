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
    // 글자색은 가독성을 위해 색상 테마(스킨)와 무관하게 항상 무채색(ntr)을 쓴다.
    /// 본문/제목 기본 텍스트
    static let text = ntr(dark: 0.96, light: 0.12)
    /// 보조 텍스트
    static let textSecondary = ntr(dark: 0.60, light: 0.40)
    /// 약한 텍스트(설명/placeholder)
    static let textTertiary = ntr(dark: 0.45, light: 0.55)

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
    /// 표면(배경·카드·보드 칸 등)용 회색조 동적 색.
    /// 선택된 색상 테마(`ColorTheme.active`)가 있으면 무채색에 그 색을 옅게 섞어 앱 전체 분위기를 바꾼다.
    /// 클래식 테마면 무채색 그대로다. 색은 렌더링 시점에 결정돼 테마를 바꾸면 다시 그릴 때 반영된다.
    static func dyn(dark: CGFloat, light: CGFloat) -> Color {
        Color(uiColor: UIColor { trait in
            let isDark = trait.userInterfaceStyle == .dark
            return ColorTheme.active.tintedSurface(white: isDark ? dark : light, dark: isDark)
        })
    }
    /// 무채색 동적 색 (white: 값). 색상 테마와 무관하게 항상 회색조 — 글자 등 가독성이 중요한 곳에 쓴다.
    static func ntr(dark: CGFloat, light: CGFloat) -> Color {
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

// MARK: - 색상 테마 (코인으로 구매하는 스킨)

/// 코인으로 구매하는 색상 테마. 앱의 무채색 표면(배경·카드·보드 칸 등)에 대표색을 옅게 섞어
/// 전체 분위기를 바꾼다. 글자색은 가독성을 위해 테마와 무관하게 무채색을 유지한다(`Theme.ntr`).
/// - 클래식: 기본(무채색) — 모두가 처음부터 보유. 나머지는 1000코인에 판매(`RankingStore.themeCost`).
/// - 보유 여부(구매)는 `RankingStore`가, 지금 적용 중인 테마는 `AppThemeManager`가 관리한다.
struct ColorTheme: Identifiable, Equatable {
    let id: String
    let name: String
    /// 표면에 섞을 대표색(스와치·선택 강조에도 같이 쓴다). 클래식은 `tinted == false`라 섞지 않는다.
    let r: CGFloat, g: CGFloat, b: CGFloat
    let tinted: Bool

    /// 스와치·선택 테두리에 쓰는 대표색.
    var accent: Color { Color(red: r, green: g, blue: b) }

    /// 무채색(white) 표면에 테마 대표색을 옅게 섞어 돌려준다. 다크는 조금 더 진하게 섞어 색을 또렷하게.
    func tintedSurface(white v: CGFloat, dark: Bool) -> UIColor {
        guard tinted else { return UIColor(white: v, alpha: 1) }
        let mix: CGFloat = dark ? 0.18 : 0.14
        return UIColor(red:   v * (1 - mix) + r * mix,
                       green: v * (1 - mix) + g * mix,
                       blue:  v * (1 - mix) + b * mix,
                       alpha: 1)
    }

    /// 미리보기 스와치용 — 적용 여부와 무관하게 이 테마 고유의 표면색을 만든다.
    func swatch(_ white: CGFloat) -> Color {
        Color(uiColor: UIColor { self.tintedSurface(white: white, dark: $0.userInterfaceStyle == .dark) })
    }

    /// 기본 무료 테마(무채색). 항상 보유.
    static let classic = ColorTheme(id: "classic", name: "클래식", r: 0.5, g: 0.5, b: 0.5, tinted: false)

    /// 전체 카탈로그 — 첫 번째는 무료 클래식, 나머지는 유료(1000코인).
    static let all: [ColorTheme] = [
        classic,
        ColorTheme(id: "ocean",    name: "오션",     r: 0.20, g: 0.55, b: 0.90, tinted: true),
        ColorTheme(id: "forest",   name: "포레스트", r: 0.18, g: 0.62, b: 0.50, tinted: true),
        ColorTheme(id: "sunset",   name: "선셋",     r: 0.95, g: 0.55, b: 0.30, tinted: true),
        ColorTheme(id: "lavender", name: "라벤더",   r: 0.60, g: 0.50, b: 0.90, tinted: true),
        ColorTheme(id: "rose",     name: "로즈",     r: 0.92, g: 0.45, b: 0.62, tinted: true),
    ]

    /// id로 테마를 찾는다. 없으면 클래식.
    static func named(_ id: String) -> ColorTheme { all.first { $0.id == id } ?? classic }

    /// `Theme`의 색 클로저가 (렌더링 중, 메인이 아닐 수 있는 스레드에서) 읽는 "지금 적용 중인 테마".
    /// 선택을 바꿀 때 `AppThemeManager`가 메인에서 갱신한다. 최악의 경우라도 시각적으로 무해한 경쟁뿐이다.
    nonisolated(unsafe) static var active: ColorTheme = .classic
}

/// 지금 적용 중인 색상 테마를 보관·반영하는 전역 상태(라이트/다크 `ThemeManager`와 별개).
/// - `selectedID`를 바꾸면 UserDefaults에 저장되고 `ColorTheme.active`가 갱신돼 다음 렌더부터 앱 전체 표면색이 바뀐다.
/// - 보유(구매) 여부는 `RankingStore`가 관리하므로, 선택은 보유한 테마에 대해서만 호출한다.
@MainActor
final class AppThemeManager: ObservableObject {
    static let shared = AppThemeManager()

    @Published var selectedID: String {
        didSet {
            UserDefaults.standard.set(selectedID, forKey: Self.key)
            ColorTheme.active = ColorTheme.named(selectedID)
        }
    }

    private static let key = "settings.colorTheme"

    private init() {
        let saved = UserDefaults.standard.string(forKey: Self.key) ?? ColorTheme.classic.id
        selectedID = saved
        ColorTheme.active = ColorTheme.named(saved)   // init에선 didSet이 안 불리므로 직접 반영
    }

    /// 지금 적용 중인 테마.
    var current: ColorTheme { ColorTheme.named(selectedID) }

    /// 보유한 테마로 전환한다(보유 확인은 호출부에서). 같은 값이면 아무 일도 하지 않는다.
    func select(_ id: String) { if selectedID != id { selectedID = id } }
}
