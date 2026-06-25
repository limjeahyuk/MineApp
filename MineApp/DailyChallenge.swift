import Foundation

/// 일일 도전과제 — 매일 풀에서 결정적으로 몇 개가 뽑히고, 목표를 채우면 코인(황금지뢰)을 준다.
///
/// 장기 업적(`Title.achievements`)과 다른 점: ① 매일 갱신되고 ② 보상이 코인이며 ③ '받기'로 수령한다.
/// - 진행도·수령·날짜 롤오버 저장은 `RankingStore`가, 카탈로그(이 파일)는 순수 데이터다.
/// - 풀을 늘리려면 `DailyChallenge.pool`에 한 줄 추가하면 끝(단일 출처 — `Title.all`과 같은 철학).

// MARK: - 미션 종류

/// 일일 도전과제의 종류. rawValue는 진행도/수령 저장 키로도 쓰이므로 바꾸지 않는다.
enum DailyKind: String, CaseIterable, Codable {
    case clears        // 솔로 클리어 횟수
    case raceWins      // 대전 승리 횟수
    case golden        // 황금지뢰 발견 수
    case draws         // 뽑기 횟수
    case touch         // '너에게 닿기를'(협동) 성공 횟수
}

// MARK: - 미션 한 개

/// 일일 도전과제 한 개(순수 데이터). 목표치를 채우면 보상 코인을 받을 수 있다.
struct DailyChallenge: Identifiable, Equatable {
    let kind: DailyKind
    /// 카드에 보이는 미션 설명.
    let title: String
    /// 목표치(오늘 이만큼 누적하면 달성).
    let goal: Int
    /// 달성 보상(코인).
    let reward: Int
    /// 카드 왼쪽 아이콘(SF Symbol).
    let icon: String

    /// 종류당 하나뿐이라 kind를 그대로 식별자로 쓴다(진행도/수령 저장 키와 동일).
    var id: String { kind.rawValue }

    // MARK: 카탈로그 (단일 출처)

    /// 전체 미션 풀 — 매일 이 중 `dailyCount`개가 뽑힌다. 추가/튜닝은 여기 한 곳에서.
    /// 보상은 '가벼움' 기준(미션당 15~30코인) — 하루 3개를 다 깨면 합 ~55~70코인.
    static let pool: [DailyChallenge] = [
        DailyChallenge(kind: .clears,   title: "아무 난이도나 3판 클리어",   goal: 3, reward: 20, icon: "flag.checkered"),
        DailyChallenge(kind: .raceWins, title: "대전에서 1승 하기",         goal: 1, reward: 25, icon: "bolt.fill"),
        DailyChallenge(kind: .golden,   title: "황금지뢰 5개 발견하기",      goal: 5, reward: 20, icon: "seal.fill"),
        DailyChallenge(kind: .draws,    title: "뽑기 1회 돌리기",           goal: 1, reward: 15, icon: "gift.fill"),
        DailyChallenge(kind: .touch,    title: "‘너에게 닿기를’ 1회 성공",   goal: 1, reward: 25, icon: "hands.clap.fill"),
    ]

    /// 하루에 노출하는 미션 개수.
    static let dailyCount = 3

    /// 주어진 날짜 키("yyyy-MM-dd")의 오늘 미션들(결정적). 같은 날이면 항상 같고, 날짜가 바뀌면 풀이 회전한다.
    /// 날짜+kind를 시드로 풀을 결정적으로 정렬해 앞에서 `dailyCount`개를 고른다.
    /// `RankingStore`를 건드리지 않는 순수 함수라 SelfTest가 init 부작용 없이 검증할 수 있다.
    static func forDay(_ dayKey: String) -> [DailyChallenge] {
        let ordered = pool.sorted { seededHash(dayKey + $0.kind.rawValue) < seededHash(dayKey + $1.kind.rawValue) }
        return Array(ordered.prefix(dailyCount))
    }

    /// kind로 풀에서 미션을 찾는다.
    static func named(_ kind: DailyKind) -> DailyChallenge? { pool.first { $0.kind == kind } }

    /// 결정적 해시(FNV-1a, 32bit) — 날짜+kind를 안정적으로 섞는다.
    /// `String.hashValue`는 실행마다 시드(SipHash)가 달라 프로세스 간 결정성이 깨지므로 쓰지 않는다.
    private static func seededHash(_ s: String) -> UInt32 {
        var h: UInt32 = 2166136261                      // FNV offset basis
        for b in s.utf8 { h = (h ^ UInt32(b)) &* 16777619 }   // XOR 후 FNV prime 곱(오버플로 허용)
        return h
    }
}
