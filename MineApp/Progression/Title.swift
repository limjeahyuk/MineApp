import SwiftUI

/// 칭호(타이틀) 시스템 — 데이터 모델 + 전체 카탈로그 + 이름 밑에 붙는 배지 뷰.
///
/// 칭호는 기존 "색상 테마(스킨)"과 닮은꼴이다(보유 = id 집합, 구매 = 코인, 영구 자산 + 클라우드 백업).
/// 차이는 ① 대부분 도전과제(업적) 달성으로 해금되고, ② 일부는 히든, ③ 닉네임 밑에 작게 노출된다는 점.
/// - 보유/장착/진행도 평가·저장은 `RankingStore`가, 카탈로그(이 파일)는 순수 데이터다.
/// - 카탈로그를 늘리려면 `Title.all`에 한 줄 추가하면 끝(단일 출처).

// MARK: - 희귀도

/// 칭호 희귀도 — 배지 색과 강조에 쓴다.
enum TitleRarity: Int, Comparable {
    case common, rare, epic, legendary

    static func < (l: TitleRarity, r: TitleRarity) -> Bool { l.rawValue < r.rawValue }

    /// 배지/카드 강조색.
    var color: Color {
        switch self {
        case .common:    return Color(red: 0.62, green: 0.65, blue: 0.70)   // 회색
        case .rare:      return Color(red: 0.30, green: 0.62, blue: 0.95)   // 파랑
        case .epic:      return Color(red: 0.67, green: 0.46, blue: 0.96)   // 보라
        case .legendary: return Color(red: 0.98, green: 0.78, blue: 0.30)   // 금색
        }
    }

    var label: String {
        switch self {
        case .common:    return "일반"
        case .rare:      return "레어"
        case .epic:      return "에픽"
        case .legendary: return "전설"
        }
    }

    /// 배지 앞 아이콘 — 희귀도가 높을수록 화려하게.
    var icon: String {
        switch self {
        case .common:    return "rosette"
        case .rare:      return "seal.fill"
        case .epic:      return "sparkles"
        case .legendary: return "crown.fill"
        }
    }
}

// MARK: - 업적 조건

/// 업적 달성 조건(순수 데이터). 실제 평가는 통계를 가진 `RankingStore.goalProgress(_:)`가 한다.
/// "count up"형(목표치까지 누적)과 "threshold"형(시간 이하 달성)을 한 enum으로 표현하고,
/// 평가 결과는 (현재값, 목표값, 달성여부)로 통일한다.
enum Goal: Equatable {
    case clears(Difficulty, Int)      // 특정 난이도 N회 클리어
    case totalClears(Int)             // 전체 난이도 합산 N회 클리어
    case bestUnder(Difficulty, Int)   // 특정 난이도 최고기록이 N초 이하
    case raceWins(Int)                // 대전 누적 N승
    case winStreak(Int)               // 대전 N연승(최고 연승 기준)
    case touchClears(Int)             // 협동("너에게 닿기를") N회 성공
    case touchUnder(Int)              // 협동 최고기록이 N초 이하
    case noItemClear(Difficulty, Int) // 아이템 없이 특정 난이도를 N회 클리어(기본 모드) — 고급·최고급만 사용
    case goldenMines(Int)             // 황금지뢰 누적 N개 발견
    case draws(Int)                   // 뽑기 누적 N회
    case jackpot(Int)                 // x3 뽑기 잭팟 N회
    case themesOwned(Int)             // 색상 테마 N개 보유
    case coinsAtLeast(Int)            // 코인 N개 보유(현재 잔액)
}

// MARK: - 칭호 획득 경로

/// 칭호를 얻는 방법.
enum TitleSource: Equatable {
    case starter                 // 처음부터 보유
    case achievement(Goal)       // 도전과제 달성 시 해금
    case purchase(cost: Int)     // 코인으로 구매
}

// MARK: - 칭호

/// 칭호 한 개.
struct Title: Identifiable, Equatable {
    /// 영구 저장 키. 이름을 바꿔도 보유가 유지되도록 id는 고정한다.
    let id: String
    /// 닉네임 밑/카드에 보이는 칭호 텍스트.
    let name: String
    let rarity: TitleRarity
    let source: TitleSource
    /// 잠금 상태에서 보여줄 획득 방법 안내.
    let hint: String
    /// 히든 칭호 — 해금 전에는 이름·조건을 `???`로 가린다.
    var hidden: Bool = false

    /// 구매형이면 비용(코인), 아니면 nil.
    var purchaseCost: Int? {
        if case .purchase(let c) = source { return c }
        return nil
    }
    /// 업적형이면 조건, 아니면 nil.
    var goal: Goal? {
        if case .achievement(let g) = source { return g }
        return nil
    }
    var isStarter: Bool { if case .starter = source { return true } else { return false } }

    // MARK: 카탈로그 (단일 출처)

    /// 전체 칭호 카탈로그. 추가/튜닝은 여기 한 곳에서.
    static let all: [Title] = [
        // 스타터
        Title(id: "rookie", name: "지뢰 입문자", rarity: .common, source: .starter,
              hint: "처음부터 함께하는 칭호"),

        // 클리어형
        Title(id: "grad_beginner", name: "초급 졸업", rarity: .common,
              source: .achievement(.clears(.beginner, 10)), hint: "초급 10회 클리어"),
        Title(id: "hunter_inter", name: "중급 사냥꾼", rarity: .rare,
              source: .achievement(.clears(.intermediate, 10)), hint: "중급 10회 클리어"),
        Title(id: "expert_pro", name: "고급 전문가", rarity: .rare,
              source: .achievement(.clears(.expert, 10)), hint: "고급 10회 클리어"),
        Title(id: "ultimate_conq", name: "최고급 정복자", rarity: .epic,
              source: .achievement(.clears(.ultimate, 5)), hint: "최고급 5회 클리어"),
        Title(id: "mine_master", name: "지뢰 마스터", rarity: .epic,
              source: .achievement(.totalClears(100)), hint: "전체 100회 클리어"),
        Title(id: "flawless_expert", name: "고급 무결점", rarity: .epic,
              source: .achievement(.noItemClear(.expert, 1)), hint: "아이템 없이 고급 클리어"),
        Title(id: "flawless_ultimate", name: "최고급 무결점", rarity: .legendary,
              source: .achievement(.noItemClear(.ultimate, 1)), hint: "아이템 없이 최고급 클리어"),

        // 스피드형
        Title(id: "speedrunner", name: "스피드러너", rarity: .rare,
              source: .achievement(.bestUnder(.beginner, 5)), hint: "초급을 5초 이내에 클리어"),
        Title(id: "flash_inter", name: "전광석화", rarity: .epic,
              source: .achievement(.bestUnder(.intermediate, 40)), hint: "중급을 40초 이내에 클리어"),

        // 대전형
        Title(id: "race_rookie", name: "대전 새내기", rarity: .common,
              source: .achievement(.raceWins(1)), hint: "대전에서 1승"),
        Title(id: "streak5", name: "연승가도", rarity: .rare,
              source: .achievement(.winStreak(5)), hint: "대전 5연승"),
        Title(id: "duelist", name: "승부사", rarity: .epic,
              source: .achievement(.raceWins(50)), hint: "대전에서 50승"),

        // 협동형
        Title(id: "soulmate", name: "환상의 짝꿍", rarity: .rare,
              source: .achievement(.touchClears(10)), hint: "‘너에게 닿기를’ 10회 성공"),
        Title(id: "telepathy", name: "텔레파시", rarity: .epic,
              source: .achievement(.touchUnder(30)), hint: "‘너에게 닿기를’ 30초 이내 성공"),

        // 경제/뽑기형
        Title(id: "golden_hand", name: "황금손", rarity: .rare,
              source: .achievement(.goldenMines(100)), hint: "황금지뢰 100개 발견"),
        Title(id: "gacha_addict", name: "뽑기 중독", rarity: .rare,
              source: .achievement(.draws(100)), hint: "뽑기 100회"),
        Title(id: "collector", name: "수집가", rarity: .rare,
              source: .achievement(.themesOwned(3)), hint: "색상 테마 3개 보유"),

        // 히든
        Title(id: "jackpot", name: "잭팟 주인공", rarity: .legendary,
              source: .achievement(.jackpot(1)), hint: "x3 뽑기에서 잭팟 터뜨리기", hidden: true),
        Title(id: "millionaire", name: "지뢰 백만장자", rarity: .epic,
              source: .achievement(.coinsAtLeast(9999)), hint: "코인 9,999개 보유", hidden: true),

        // 구매형(코인)
        Title(id: "supporter", name: "후원자", rarity: .rare,
              source: .purchase(cost: 1000), hint: "상점에서 코인으로 구매"),
        Title(id: "gold_member", name: "골드 멤버", rarity: .epic,
              source: .purchase(cost: 1500), hint: "상점에서 코인으로 구매"),
        Title(id: "vip", name: "VIP", rarity: .legendary,
              source: .purchase(cost: 5000), hint: "상점에서 코인으로 구매"),
    ]

    /// 도전과제(업적)로 얻는 칭호.
    static var achievements: [Title] { all.filter { if case .achievement = $0.source { return true } else { return false } } }
    /// 코인으로 사는 칭호.
    static var purchasables: [Title] { all.filter { $0.purchaseCost != nil } }
    /// 처음부터 보유하는 칭호 id 집합.
    static var starterIDs: Set<String> { Set(all.filter { $0.isStarter }.map(\.id)) }

    /// id로 칭호를 찾는다.
    static func named(id: String) -> Title? { all.first { $0.id == id } }
    /// 표시 이름으로 칭호를 찾는다(랭킹/멀티는 이름 문자열만 주고받으므로 희귀도 색 복원용). 이름은 카탈로그에서 유일.
    static func byName(_ name: String) -> Title? { all.first { $0.name == name } }
}

/// 칭호 카드의 표시 상태(업적탭 UI용). `RankingStore.titleState(_:)`가 돌려준다.
enum TitleState: Equatable {
    case equipped                                   // 착용 중
    case owned                                      // 보유(탭하면 착용)
    case purchasable(cost: Int, affordable: Bool)   // 코인 구매 가능
    case locked                                     // 도전과제 미달성(잠김)
}

// MARK: - 이름 밑 배지

/// 닉네임 아래에 작게 붙는 칭호 배지. 멀티·랭킹·프로필·업적탭 공용.
/// `name`이 비어 있으면(미착용) 아무것도 그리지 않는다. 희귀도 색은 카탈로그에서 이름으로 복원한다.
struct TitleBadgeView: View {
    let name: String
    /// 글자 크기(기본 10pt — 이름 밑 보조 텍스트 크기).
    var size: CGFloat = 10

    var body: some View {
        if name.isEmpty {
            EmptyView()
        } else {
            let rarity = Title.byName(name)?.rarity ?? .common
            HStack(spacing: 4) {
                Image(systemName: rarity.icon)
                    .font(.system(size: size - 1, weight: .bold))
                Text(name)
                    .font(.system(size: size, weight: .heavy))
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
            }
            .foregroundStyle(rarity.color)
            .padding(.horizontal, size * 0.8)
            .padding(.vertical, size * 0.3)
            .background(
                Capsule().fill(
                    LinearGradient(
                        colors: [rarity.color.opacity(0.24), rarity.color.opacity(0.10)],
                        startPoint: .top, endPoint: .bottom
                    )
                )
            )
            .overlay(Capsule().stroke(rarity.color.opacity(0.45), lineWidth: 0.8))
            // 전설 칭호만 은은하게 빛나게 — 시선이 자연스럽게 가도록.
            .shadow(color: rarity.color.opacity(rarity == .legendary ? 0.40 : 0), radius: 4, y: 1)
        }
    }
}
