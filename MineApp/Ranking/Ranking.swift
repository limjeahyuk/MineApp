import Foundation
import Combine
#if canImport(FirebaseFirestore)
import FirebaseFirestore
#endif
// 보안 규칙(auth != null)을 만족시키려면 랭킹 읽기/쓰기 전에도 익명 로그인이 필요하다.
#if canImport(FirebaseAuth)
import FirebaseAuth
#endif

/// 랭킹 한 줄 — 한 번의 클리어 기록(난이도 + 시간).
struct ScoreEntry: Identifiable, Codable, Equatable {
    var id: String = UUID().uuidString
    var name: String
    var difficulty: String       // Difficulty.rawValue ("초급"·"중급"·"고급"·"최고급")
    var timeSec: Int
    var date: Date = Date()
    var deviceId: String = ""    // 내 기록 식별용(온라인 목록에서 "나" 표시)
    /// 기록 당시 장착 칭호(랭킹 행에 배지로 표시). 온라인 제출/표시 전용 —
    /// 로컬 기록 영속화(Codable)에는 넣지 않는다(기존 저장본 디코드 호환 + 개인 history엔 불필요).
    var title: String = ""

    // title을 제외해 과거 저장본(키 없음)도 그대로 디코드된다(누락 시 기본값 "").
    enum CodingKeys: String, CodingKey { case id, name, difficulty, timeSec, date, deviceId }

    var diff: Difficulty? { Difficulty(rawValue: difficulty) }
}

/// 로컬 개인 기록 + 닉네임 보관 + 온라인 랭킹 제출/조회 중계.
/// - 로컬: 난이도별 모든 솔로 클리어를 UserDefaults에 저장(최고/최근 계산).
/// - 온라인: 개인 신기록일 때만 Firestore에 1인 1행(난이도별)으로 갱신한다.
@MainActor
final class RankingStore: ObservableObject {
    static let shared = RankingStore()

    @Published var nickname: String {
        didSet {
            // 복원(클라우드 머지)으로 인한 변경은 "사용자 설정"으로 치지 않는다.
            guard !isRestoring else { return }
            defaults.set(nickname, forKey: Keys.nickname)
            nicknameSetByUser = true
            backupIfLinked()
        }
    }
    @Published private(set) var localRecords: [ScoreEntry] = []

    /// 대전 누적 전적 (승/패/무). UserDefaults에 보관.
    @Published private(set) var raceWins: Int = 0
    @Published private(set) var raceLosses: Int = 0
    @Published private(set) var raceDraws: Int = 0

    /// "너에게 닿기를"(협동) 최고 기록(초, 짧을수록 좋음). 없으면 nil. UserDefaults + (연동 시) 클라우드 백업.
    @Published private(set) var touchBest: Int? = nil

    /// 상점 화폐(코인). 광고 보상·구매로 늘어난다. UserDefaults + (연동 시) 클라우드 백업.
    @Published private(set) var coins: Int = 0
    /// 오늘 보상형 광고를 본(보상받은) 횟수(0…dailyAdLimit). 날짜가 바뀌면 0으로 리셋된다.
    /// 기기·하루 단위 throttle이라 클라우드에는 동기화하지 않는다(코인 잔액만 백업).
    @Published private(set) var adsWatchedToday: Int = 0
    /// 뽑기로 얻은 '자동깃발' 보유 수. 게임에서 자동깃발을 쓰면 여기서 차감된다(영구 인벤토리).
    /// UserDefaults + (연동 시) 클라우드 백업.
    @Published private(set) var ownedFlags: Int = 0
    /// 뽑기로 얻은 '확성기' 보유 수. ‘너에게 닿기를’에서 내 위치를 파트너에게 알릴 때 1개씩 쓴다(영구 인벤토리).
    /// 자동깃발과 같은 방식이지만 협동 모드 전용이라 다른 곳에서는 소비되지 않는다. UserDefaults + (연동 시) 클라우드 백업.
    @Published private(set) var ownedMegaphones: Int = 0

    /// 뽑기로 얻은 '레이더' 보유 수. 솔로·대전에서 남은 숫자칸을 랜덤으로 열 때 1개씩 쓴다(영구 인벤토리).
    /// 자동깃발과 같은 방식이며 협동/보물찾기에서는 쓰이지 않는다. UserDefaults + (연동 시) 클라우드 백업.
    @Published private(set) var ownedRadars: Int = 0

    /// 구매한 색상 테마(스킨) id 집합. 기본 테마(classic)는 항상 포함된다.
    /// 코인으로 구매하는 영구 자산이라 아이템과 같은 방식으로 UserDefaults + (연동 시) 클라우드 백업한다.
    @Published private(set) var ownedThemeIDs: Set<String> = ["classic"]

    /// 보유(업적 해금·코인 구매)한 칭호 id 집합. 스타터 칭호는 항상 포함된다.
    /// 색상 테마와 같은 영구 자산이라 UserDefaults + (연동 시) 클라우드 백업한다.
    @Published private(set) var unlockedTitleIDs: Set<String> = Title.starterIDs
    /// 지금 장착한 칭호 id(닉네임 밑에 표시). nil = 미착용. 멀티/랭킹으로도 전송된다.
    @Published private(set) var equippedTitleID: String? = nil

    // 업적 평가용 누적 카운터(영구). UserDefaults + (연동 시) 클라우드 백업한다.
    /// 황금지뢰 누적 발견 수.
    @Published private(set) var goldenMinesFound: Int = 0
    /// 뽑기 누적 횟수(단일 1, x3은 3씩).
    @Published private(set) var gachaDraws: Int = 0
    /// x3 뽑기 잭팟 누적 횟수.
    @Published private(set) var gachaJackpots: Int = 0
    /// 대전 최고 연승.
    @Published private(set) var bestWinStreak: Int = 0
    /// 협동("너에게 닿기를") 누적 성공 횟수.
    @Published private(set) var touchClears: Int = 0
    /// 아이템(자동깃발)을 하나도 쓰지 않고 고급을 솔로 클리어한 누적 횟수. '고급 무결점' 칭호 판정용.
    @Published private(set) var noItemExpertClears: Int = 0
    /// 아이템(자동깃발)을 하나도 쓰지 않고 최고급을 솔로 클리어한 누적 횟수. '최고급 무결점' 칭호 판정용.
    @Published private(set) var noItemUltimateClears: Int = 0
    /// 현재 진행 중인 연승(파생값) — bestWinStreak 계산용. 저장하지만 클라우드 백업은 안 한다.
    private var currentWinStreak: Int = 0

    // 일일 도전과제(데일리) — 기기·하루 단위라 클라우드 백업하지 않는다(받은 코인은 잔액으로만 백업된다).
    /// 오늘 날짜 키("yyyy-MM-dd"). 바뀌면 진행/수령을 리셋한다(광고 시청 리셋과 같은 방식).
    private var dailyDay = ""
    /// 오늘 미션 진행값(kind.rawValue → 누적). 오늘 뽑힌 미션의 kind만 쌓는다.
    @Published private(set) var dailyProgress: [String: Int] = [:]
    /// 오늘 보상을 받은 미션 kind 집합(중복 수령 방지).
    @Published private(set) var dailyClaimed: Set<String> = []

    /// 갓 해금한 칭호(축하 배너용). RootView가 관찰해 잠깐 띄우고 nil로 되돌린다.
    @Published var pendingUnlockToast: Title? = nil

    /// 보상형 광고 하루 최대 시청(=보상) 횟수.
    static let dailyAdLimit = 5
    /// 광고 1회 시청 보상 코인 수.
    static let adRewardCoins = 30
    /// 첫 실행 시 1회 지급하는 시작 코인.
    static let startingCoins = 100
    /// 자동깃발 기능 도입 후 첫 실행 시 1회 지급하는 시작 자동깃발(0에서 시작하지 않도록). 튜닝 포인트.
    static let startingFlags = 10
    /// 확성기 도입 후 첫 실행 시 1회 지급하는 시작 확성기(0에서 시작하지 않도록). 튜닝 포인트.
    static let startingMegaphones = 5
    /// 레이더 도입 후 첫 실행 시 1회 지급하는 시작 레이더(0에서 시작하지 않도록). 튜닝 포인트.
    static let startingRadars = 5
    /// 뽑기 1회 비용(코인).
    static let drawCost = 30
    /// x3 뽑기 비용(코인) — 1회 비용의 3배.
    static let tripleDrawCost = drawCost * 3
    /// 황금지뢰 1개 발견 보상(코인).
    static let goldenMineReward = 10
    /// 색상 테마(스킨) 1개 구매 비용(코인). 모든 유료 테마 공통.
    static let themeCost = 1000

    /// 기기 고유 ID(내 랭킹 기록 식별용). 계정 삭제 시 새로 발급해 이전 기록과 분리한다.
    private(set) var deviceId: String
    /// 사용자가 닉네임을 직접 정했는지(머지 시 로컬 우선 판단용). 복원 중 변경은 제외.
    private(set) var nicknameSetByUser = false
    /// 마지막으로 클라우드에 백업한 기기의 deviceId(전적 머지 정책 키).
    private var lastSyncedDeviceId = ""
    /// 클라우드 복원으로 프로퍼티를 갱신하는 동안 true(닉네임 didSet 가드).
    private var isRestoring = false
    /// 오늘 날짜 키("yyyy-MM-dd") — 광고 시청 횟수 리셋 경계. 바뀌면 adsWatchedToday를 0으로.
    private var adRewardDay = ""
    private let online = RankingService()
    private let backup = UserBackupService()
    private let defaults = UserDefaults.standard

    private enum Keys {
        static let nickname = "ranking.nickname"
        static let deviceId = "ranking.deviceId"
        static let records  = "ranking.localRecords"
        static let wins     = "ranking.raceWins"
        static let losses   = "ranking.raceLosses"
        static let draws    = "ranking.raceDraws"
        static let touchBest = "ranking.touchBest"
        static let nicknameSetByUser  = "ranking.nicknameSetByUser"
        static let lastSyncedDeviceId = "ranking.lastSyncedDeviceId"
        static let coins            = "shop.coins"
        static let adsWatchedToday  = "shop.adsWatchedToday"
        static let adRewardDay      = "shop.adRewardDay"
        static let startGranted     = "shop.startGranted"   // 시작 코인 1회 지급 여부
        static let ownedFlags       = "shop.ownedFlags"
        static let starterFlagsGranted = "shop.starterFlagsGranted"   // 시작 자동깃발 1회 지급 여부
        static let ownedMegaphones  = "shop.ownedMegaphones"
        static let starterMegaphonesGranted = "shop.starterMegaphonesGranted"   // 시작 확성기 1회 지급 여부
        static let ownedRadars      = "shop.ownedRadars"
        static let starterRadarsGranted = "shop.starterRadarsGranted"   // 시작 레이더 1회 지급 여부
        static let ownedThemes      = "shop.ownedThemes"       // 구매한 색상 테마 id 목록
        static let unlockedTitles   = "titles.unlocked"       // 보유 칭호 id 목록
        static let equippedTitle    = "titles.equipped"       // 장착 칭호 id("" = 미착용)
        static let goldenMinesFound = "stats.goldenMinesFound"
        static let gachaDraws       = "stats.gachaDraws"
        static let gachaJackpots    = "stats.gachaJackpots"
        static let bestWinStreak    = "stats.bestWinStreak"
        static let currentWinStreak = "stats.currentWinStreak"
        static let touchClears      = "stats.touchClears"
        static let noItemExpertClears   = "stats.noItemExpertClears"
        static let noItemUltimateClears = "stats.noItemUltimateClears"
        static let dailyDay         = "daily.day"        // 일일 도전과제 오늘 날짜 키(바뀌면 진행/수령 리셋)
        static let dailyProgress    = "daily.progress"   // [kind.rawValue: 오늘 진행값]
        static let dailyClaimed     = "daily.claimed"    // 오늘 수령 완료한 kind 목록
    }

    private init() {
        // 기기 고유 ID(내 기록 식별용) — 없으면 발급해 저장
        if let id = defaults.string(forKey: Keys.deviceId) {
            deviceId = id
        } else {
            let id = UUID().uuidString
            defaults.set(id, forKey: Keys.deviceId)
            deviceId = id
        }
        nickname = defaults.string(forKey: Keys.nickname) ?? RankingStore.randomName()
        if let data = defaults.data(forKey: Keys.records),
           let saved = try? JSONDecoder().decode([ScoreEntry].self, from: data) {
            localRecords = saved
        }
        raceWins   = defaults.integer(forKey: Keys.wins)
        raceLosses = defaults.integer(forKey: Keys.losses)
        raceDraws  = defaults.integer(forKey: Keys.draws)
        // 협동 최고 기록: 저장값이 0보다 크면 기록 있음, 아니면 nil(미기록).
        let savedTouch = defaults.integer(forKey: Keys.touchBest)
        touchBest = savedTouch > 0 ? savedTouch : nil
        nicknameSetByUser  = defaults.bool(forKey: Keys.nicknameSetByUser)
        lastSyncedDeviceId = defaults.string(forKey: Keys.lastSyncedDeviceId) ?? ""
        // 코인: 첫 실행이면 시작 코인을 1회 지급한다(이후 실행은 저장된 잔액을 그대로 쓴다).
        if defaults.bool(forKey: Keys.startGranted) {
            coins = defaults.integer(forKey: Keys.coins)
        } else {
            coins = Self.startingCoins
            defaults.set(coins, forKey: Keys.coins)
            defaults.set(true, forKey: Keys.startGranted)
        }
        ownedFlags      = defaults.integer(forKey: Keys.ownedFlags)
        // 자동깃발: 도입 후 첫 실행이면 시작 지급을 1회 더해 준다(신규·기존 유저가 0에서 시작하지 않도록).
        if !defaults.bool(forKey: Keys.starterFlagsGranted) {
            ownedFlags += Self.startingFlags
            defaults.set(ownedFlags, forKey: Keys.ownedFlags)
            defaults.set(true, forKey: Keys.starterFlagsGranted)
        }
        ownedMegaphones = defaults.integer(forKey: Keys.ownedMegaphones)
        // 확성기: 도입 후 첫 실행이면 시작 지급을 1회 더해 준다(자동깃발과 동일 패턴).
        if !defaults.bool(forKey: Keys.starterMegaphonesGranted) {
            ownedMegaphones += Self.startingMegaphones
            defaults.set(ownedMegaphones, forKey: Keys.ownedMegaphones)
            defaults.set(true, forKey: Keys.starterMegaphonesGranted)
        }
        ownedRadars = defaults.integer(forKey: Keys.ownedRadars)
        // 레이더: 도입 후 첫 실행이면 시작 지급을 1회 더해 준다(자동깃발과 동일 패턴).
        if !defaults.bool(forKey: Keys.starterRadarsGranted) {
            ownedRadars += Self.startingRadars
            defaults.set(ownedRadars, forKey: Keys.ownedRadars)
            defaults.set(true, forKey: Keys.starterRadarsGranted)
        }
        // 색상 테마: 저장된 구매 목록 + 기본(classic)은 항상 포함.
        ownedThemeIDs = Set(defaults.stringArray(forKey: Keys.ownedThemes) ?? []).union(["classic"])
        // 칭호: 저장된 보유 목록 + 스타터는 항상 포함. 장착은 ""이면 미착용.
        unlockedTitleIDs = Set(defaults.stringArray(forKey: Keys.unlockedTitles) ?? []).union(Title.starterIDs)
        let savedEquipped = defaults.string(forKey: Keys.equippedTitle) ?? ""
        equippedTitleID = savedEquipped.isEmpty ? nil : savedEquipped
        // 업적 카운터
        goldenMinesFound = defaults.integer(forKey: Keys.goldenMinesFound)
        gachaDraws       = defaults.integer(forKey: Keys.gachaDraws)
        gachaJackpots    = defaults.integer(forKey: Keys.gachaJackpots)
        bestWinStreak    = defaults.integer(forKey: Keys.bestWinStreak)
        currentWinStreak = defaults.integer(forKey: Keys.currentWinStreak)
        touchClears      = defaults.integer(forKey: Keys.touchClears)
        noItemExpertClears   = defaults.integer(forKey: Keys.noItemExpertClears)
        noItemUltimateClears = defaults.integer(forKey: Keys.noItemUltimateClears)
        adsWatchedToday = defaults.integer(forKey: Keys.adsWatchedToday)
        adRewardDay     = defaults.string(forKey: Keys.adRewardDay) ?? ""
        rollOverAdDayIfNeeded()   // 마지막 시청 이후 날짜가 지났으면 오늘 횟수를 리셋
        // 일일 도전과제: 저장값 로드 후 날짜가 지났으면 진행/수령을 리셋한다.
        dailyDay      = defaults.string(forKey: Keys.dailyDay) ?? ""
        dailyProgress = (defaults.dictionary(forKey: Keys.dailyProgress) as? [String: Int]) ?? [:]
        dailyClaimed  = Set(defaults.stringArray(forKey: Keys.dailyClaimed) ?? [])
        rollOverDailyIfNeeded()
        // 기존 통계로 이미 충족된 업적을 조용히 해금(배너 없이) — 신규 도입/기존 유저 마이그레이션.
        refreshAchievements(announce: false)
    }

    // MARK: - 대전 전적

    /// 총 대전 수(무승부 포함).
    var raceTotal: Int { raceWins + raceLosses + raceDraws }

    /// 승률(%) — 무승부는 분모에서 제외(승 / (승+패)). 전적 없으면 0.
    var raceWinRate: Int {
        let decided = raceWins + raceLosses
        guard decided > 0 else { return 0 }
        return Int((Double(raceWins) / Double(decided) * 100).rounded())
    }

    /// 대전 한 판 결과 기록 (승/패/무). 승리는 연승을 올리고 최고 연승을 갱신한다(패배는 연승 리셋).
    func recordRace(_ result: RaceResult) {
        switch result {
        case .win:
            raceWins += 1; defaults.set(raceWins, forKey: Keys.wins)
            currentWinStreak += 1
            if currentWinStreak > bestWinStreak {
                bestWinStreak = currentWinStreak
                defaults.set(bestWinStreak, forKey: Keys.bestWinStreak)
            }
            defaults.set(currentWinStreak, forKey: Keys.currentWinStreak)
            bumpDaily(.raceWins)
            GameCenterService.shared.submitRaceWins(raceWins)
            reportRaceWinAchievements()
        case .lose:
            raceLosses += 1; defaults.set(raceLosses, forKey: Keys.losses)
            currentWinStreak = 0; defaults.set(0, forKey: Keys.currentWinStreak)
        case .draw:
            raceDraws += 1; defaults.set(raceDraws, forKey: Keys.draws)
            // 무승부는 연승을 끊지 않는다(보수적).
        }
        refreshAchievements()
        backupIfLinked()
    }

    // MARK: - 코인 / 광고 보상

    /// 오늘 보상형 광고를 더 볼 수 있는 횟수(0이면 한도 소진).
    var remainingRewardedAds: Int { max(0, Self.dailyAdLimit - adsWatchedToday) }

    /// 코인 추가(광고 보상·구매). 0 이하면 무시. 저장 + (연동 시) 클라우드 백업.
    func addCoins(_ amount: Int) {
        guard amount > 0 else { return }
        coins += amount
        defaults.set(coins, forKey: Keys.coins)
        backupIfLinked()
    }

    /// 우편(선물함) 보상 지급 — 코인·아이템을 한 번에 더하고 저장 + (연동 시) 클라우드 백업.
    /// 음수/0은 무시한다. 하나라도 지급되면 마지막에 한 번만 백업한다.
    func grantMailReward(coins coinAmount: Int = 0, flags: Int = 0, megaphones: Int = 0, radars: Int = 0) {
        var changed = false
        if coinAmount > 0 { coins += coinAmount; defaults.set(coins, forKey: Keys.coins); changed = true }
        if flags > 0 { ownedFlags += flags; defaults.set(ownedFlags, forKey: Keys.ownedFlags); changed = true }
        if megaphones > 0 { ownedMegaphones += megaphones; defaults.set(ownedMegaphones, forKey: Keys.ownedMegaphones); changed = true }
        if radars > 0 { ownedRadars += radars; defaults.set(ownedRadars, forKey: Keys.ownedRadars); changed = true }
        if changed { backupIfLinked() }
    }

    /// 코인 차감(아이템 구매 등). 잔액이 부족하면 차감하지 않고 false.
    @discardableResult
    func spendCoins(_ amount: Int) -> Bool {
        guard amount > 0, coins >= amount else { return false }
        coins -= amount
        defaults.set(coins, forKey: Keys.coins)
        backupIfLinked()
        return true
    }

    /// 상점/업적 진입 등에서 호출 — 날짜가 바뀌었으면 오늘 광고 시청 횟수와 일일 도전과제를 리셋한다.
    func refreshDailyRewards() { rollOverAdDayIfNeeded(); rollOverDailyIfNeeded() }

    /// 보상형 광고 1회 시청 완료 처리 — 한도가 남아 있으면 코인을 주고 시청 횟수를 올린다.
    /// 한도 초과면 nil(보상 없음). 성공하면 지급한 코인 수를 돌려준다.
    @discardableResult
    func claimRewardedAd() -> Int? {
        rollOverAdDayIfNeeded()
        guard adsWatchedToday < Self.dailyAdLimit else { return nil }
        adsWatchedToday += 1
        defaults.set(adsWatchedToday, forKey: Keys.adsWatchedToday)
        addCoins(Self.adRewardCoins)   // 저장 + 백업은 addCoins가 처리
        return Self.adRewardCoins
    }

    // MARK: - 코인 보상 (게임에서 모으는 코인)

    /// 솔로 클리어 보상(난이도별 코인).
    static func clearReward(_ d: Difficulty) -> Int {
        switch d {
        case .beginner:     return 1
        case .intermediate: return 5
        case .expert:       return 10
        case .ultimate:     return 20
        }
    }

    /// 솔로 클리어 보상 지급 — 지급한 코인 수를 돌려준다.
    @discardableResult
    func awardClearReward(_ d: Difficulty) -> Int {
        let reward = Self.clearReward(d)
        addCoins(reward)               // 저장 + (연동 시) 백업은 addCoins가 처리
        return reward
    }

    /// 황금지뢰 1개 발견 보상 지급(+ 누적 카운터·업적 갱신).
    func awardGoldenMine() {
        addCoins(Self.goldenMineReward)
        goldenMinesFound += 1
        defaults.set(goldenMinesFound, forKey: Keys.goldenMinesFound)
        bumpDaily(.golden)
        refreshAchievements()
    }

    // MARK: - 아이템 뽑기

    /// 뽑기가 가능한지(코인이 충분한지).
    var canDraw: Bool { coins >= Self.drawCost }
    /// x3 뽑기가 가능한지(코인이 충분한지).
    var canDrawTriple: Bool { coins >= Self.tripleDrawCost }

    /// 뽑기 1회 — 코인이 충분하면 비용을 차감하고 뽑힌 아이템을 보유에 넣어 돌려준다.
    /// 코인이 모자라면 아무것도 하지 않고 nil. 추첨은 `GachaItem.drawPercent` 확률 분포를 따른다
    /// (상점의 '획득 확률' 표기와 같은 출처).
    func draw() -> GachaItem? {
        guard spendCoins(Self.drawCost) else { return nil }
        let item = GachaItem.weightedRandom()
        grant(item)
        gachaDraws += 1
        defaults.set(gachaDraws, forKey: Keys.gachaDraws)
        bumpDaily(.draws)
        refreshAchievements()
        backupIfLinked()
        return item
    }

    /// x3 뽑기 — 코인 3배(`tripleDrawCost`)를 한 번에 차감하고 3개를 뽑는다(슬롯머신 연출용).
    /// 3개가 모두 같으면 '잭팟': 보유에 모든 아이템을 3개씩 더 넣는다(히든 보상).
    /// 그 외에는 뽑힌 3개를 그대로 보유에 넣는다. 코인이 모자라면 nil.
    /// 추첨은 단일 뽑기와 같은 `GachaItem.drawPercent` 확률을 3번 독립으로 따른다.
    func drawTriple() -> TripleDrawResult? {
        guard spendCoins(Self.tripleDrawCost) else { return nil }
        let reels = [GachaItem.weightedRandom(), .weightedRandom(), .weightedRandom()]
        let jackpot = reels.allSatisfy { $0 == reels[0] }
        if jackpot {
            for item in GachaItem.allCases { grant(item, count: 3) }   // 히든: 모든 아이템 3개씩
            gachaJackpots += 1
            defaults.set(gachaJackpots, forKey: Keys.gachaJackpots)
        } else {
            for item in reels { grant(item) }
        }
        gachaDraws += 3
        defaults.set(gachaDraws, forKey: Keys.gachaDraws)
        bumpDaily(.draws, by: 3)
        refreshAchievements()
        backupIfLinked()
        return TripleDrawResult(reels: reels, jackpot: jackpot)
    }

    /// 뽑힌 아이템을 보유 인벤토리에 더해 저장한다(클라우드 백업은 호출부에서 한 번에 처리).
    private func grant(_ item: GachaItem, count: Int = 1) {
        switch item {
        case .flag:
            ownedFlags += count
            defaults.set(ownedFlags, forKey: Keys.ownedFlags)
        case .megaphone:
            ownedMegaphones += count
            defaults.set(ownedMegaphones, forKey: Keys.ownedMegaphones)
        case .radar:
            ownedRadars += count
            defaults.set(ownedRadars, forKey: Keys.ownedRadars)
        }
    }

    /// 자동깃발 1개 소비(게임에서 사용). 보유가 있으면 차감·저장·백업 후 true, 없으면 false.
    @discardableResult
    func consumeFlag() -> Bool {
        guard ownedFlags > 0 else { return false }
        ownedFlags -= 1
        defaults.set(ownedFlags, forKey: Keys.ownedFlags)
        backupIfLinked()
        return true
    }

    /// 확성기 1개 소비(‘너에게 닿기를’에서 사용). 보유가 있으면 차감·저장·백업 후 true, 없으면 false.
    @discardableResult
    func consumeMegaphone() -> Bool {
        guard ownedMegaphones > 0 else { return false }
        ownedMegaphones -= 1
        defaults.set(ownedMegaphones, forKey: Keys.ownedMegaphones)
        backupIfLinked()
        return true
    }

    /// 레이더 1개 소비(솔로·대전에서 사용). 보유가 있으면 차감·저장·백업 후 true, 없으면 false.
    @discardableResult
    func consumeRadar() -> Bool {
        guard ownedRadars > 0 else { return false }
        ownedRadars -= 1
        defaults.set(ownedRadars, forKey: Keys.ownedRadars)
        backupIfLinked()
        return true
    }


    // MARK: - 색상 테마(스킨) 구매

    /// 해당 색상 테마를 보유 중인지.
    func ownsTheme(_ id: String) -> Bool { ownedThemeIDs.contains(id) }

    /// 색상 테마 구매 — 코인이 충분하면 비용(`themeCost`)을 차감하고 보유에 추가한다.
    /// 이미 보유 중이거나 잔액이 부족하면 아무것도 하지 않고 false(코인 차감도 없음).
    @discardableResult
    func purchaseTheme(_ id: String) -> Bool {
        guard !ownedThemeIDs.contains(id) else { return false }
        guard spendCoins(Self.themeCost) else { return false }   // 잔액 부족 → 구매 취소
        ownedThemeIDs.insert(id)
        persistThemes()
        backupIfLinked()
        return true
    }

    /// 보유 테마 목록을 UserDefaults에 저장한다(클라우드 백업은 호출부에서 처리).
    private func persistThemes() {
        defaults.set(Array(ownedThemeIDs), forKey: Keys.ownedThemes)
    }

    // MARK: - 칭호 / 업적

    /// 해당 칭호를 보유(해금/구매)했는지.
    func owns(titleID id: String) -> Bool { unlockedTitleIDs.contains(id) }

    /// 지금 장착한 칭호(보유 중일 때만). 미착용/미보유면 nil.
    func equippedTitle() -> Title? {
        guard let id = equippedTitleID, unlockedTitleIDs.contains(id) else { return nil }
        return Title.named(id: id)
    }

    /// 멀티/랭킹으로 전송할 장착 칭호 이름. 미착용이면 "".
    var equippedTitleName: String { equippedTitle()?.name ?? "" }

    /// 칭호를 장착한다(nil이면 해제). 보유하지 않은 칭호는 무시한다.
    func equip(_ id: String?) {
        if let id {
            guard unlockedTitleIDs.contains(id) else { return }
            equippedTitleID = id
        } else {
            equippedTitleID = nil
        }
        defaults.set(equippedTitleID ?? "", forKey: Keys.equippedTitle)
        backupIfLinked()
    }

    /// 구매형 칭호를 코인으로 산다(테마 구매와 동일 패턴). 사면 곧바로 장착한다.
    /// 이미 보유했거나 구매형이 아니거나 잔액이 부족하면 false(코인 차감 없음).
    @discardableResult
    func purchaseTitle(_ id: String) -> Bool {
        guard let title = Title.named(id: id), let cost = title.purchaseCost else { return false }
        guard !unlockedTitleIDs.contains(id) else { return false }
        guard spendCoins(cost) else { return false }   // 잔액 부족 → 구매 취소
        unlockedTitleIDs.insert(id)
        persistTitles()
        equip(id)                                       // 저장 + 백업은 equip가 처리
        return true
    }

    /// 보유 칭호 목록을 UserDefaults에 저장한다(클라우드 백업은 호출부에서 처리).
    private func persistTitles() {
        defaults.set(Array(unlockedTitleIDs), forKey: Keys.unlockedTitles)
    }

    /// 업적 조건의 진행도 — (현재값, 목표값, 달성여부).
    /// "시간 이하"형은 현재값을 0/목표로만 두고 done으로 판단한다(진행 바는 0 또는 가득). 표시 문구는 `goalDisplay`.
    func goalProgress(_ goal: Goal) -> (current: Int, target: Int, done: Bool) {
        switch goal {
        case .clears(let d, let n):
            let c = countLocal(d);                                   return (min(c, n), n, c >= n)
        case .totalClears(let n):
            let c = Difficulty.allCases.reduce(0) { $0 + countLocal($1) }; return (min(c, n), n, c >= n)
        case .bestUnder(let d, let sec):
            let done = (bestLocal(d).map { $0 <= sec }) ?? false;    return (done ? sec : 0, sec, done)
        case .raceWins(let n):                                       return (min(raceWins, n), n, raceWins >= n)
        case .winStreak(let n):                                      return (min(bestWinStreak, n), n, bestWinStreak >= n)
        case .touchClears(let n):                                    return (min(touchClears, n), n, touchClears >= n)
        case .noItemClear(let d, let n):
            let c = (d == .ultimate) ? noItemUltimateClears : noItemExpertClears
            return (min(c, n), n, c >= n)
        case .touchUnder(let sec):
            let done = (touchBest.map { $0 <= sec }) ?? false;       return (done ? sec : 0, sec, done)
        case .goldenMines(let n):                                    return (min(goldenMinesFound, n), n, goldenMinesFound >= n)
        case .draws(let n):                                          return (min(gachaDraws, n), n, gachaDraws >= n)
        case .jackpot(let n):                                        return (min(gachaJackpots, n), n, gachaJackpots >= n)
        case .themesOwned(let n):                                    return (min(ownedThemeIDs.count, n), n, ownedThemeIDs.count >= n)
        case .coinsAtLeast(let n):                                   return (min(coins, n), n, coins >= n)
        }
    }

    /// 업적 진행도 표시 문구(업적탭용). 카운트형은 "3 / 10", 시간형은 최고기록/목표.
    func goalDisplay(_ goal: Goal) -> String {
        switch goal {
        case .bestUnder(let d, let sec):
            if let best = bestLocal(d) { return "최고 \(best)초 · 목표 \(sec)초 이내" }
            return "기록 없음 · 목표 \(sec)초 이내"
        case .touchUnder(let sec):
            if let best = touchBest { return "최고 \(best)초 · 목표 \(sec)초 이내" }
            return "기록 없음 · 목표 \(sec)초 이내"
        default:
            let p = goalProgress(goal); return "\(p.current) / \(p.target)"
        }
    }

    /// 칭호 카드의 표시 상태(착용/보유/구매가능/잠김).
    func titleState(_ title: Title) -> TitleState {
        if equippedTitleID == title.id && unlockedTitleIDs.contains(title.id) { return .equipped }
        if unlockedTitleIDs.contains(title.id) { return .owned }
        if let cost = title.purchaseCost { return .purchasable(cost: cost, affordable: coins >= cost) }
        return .locked
    }

    /// 업적형 칭호를 전부 재평가해 새로 충족된 것을 해금한다. 새로 해금한 칭호 목록을 돌려준다.
    /// - announce: true면 가장 높은 희귀도 1개를 `pendingUnlockToast`에 실어 축하 배너를 띄운다(init/머지는 false).
    /// 통계가 바뀌는 모든 지점(클리어·대전·협동·황금지뢰·뽑기)에서 호출한다.
    @discardableResult
    func refreshAchievements(announce: Bool = true) -> [Title] {
        var newly: [Title] = []
        for title in Title.achievements where !unlockedTitleIDs.contains(title.id) {
            if let g = title.goal, goalProgress(g).done {
                unlockedTitleIDs.insert(title.id)
                newly.append(title)
            }
        }
        guard !newly.isEmpty else { return [] }
        persistTitles()
        // 미착용 상태면 갓 얻은 칭호를 자동 장착(첫 보람).
        if equippedTitleID == nil, let first = newly.first {
            equippedTitleID = first.id
            defaults.set(first.id, forKey: Keys.equippedTitle)
        }
        if announce { pendingUnlockToast = newly.max { $0.rarity < $1.rarity } }
        backupIfLinked()
        return newly
    }

    // MARK: - 일일 도전과제(데일리)

    /// 오늘 뽑힌 일일 도전과제(결정적, 읽기 전용 — 뷰 body에서 호출해도 안전).
    /// 날짜 롤오버는 진입 시 `refreshDailyRewards()`와 이벤트(`bumpDaily`/`claimDaily`)가 담당한다.
    func todaysChallenges() -> [DailyChallenge] {
        DailyChallenge.forDay(Self.todayKey())
    }

    /// 일일 미션의 표시 상태 — (현재값, 목표값, 달성여부, 수령여부).
    func dailyState(_ kind: DailyKind) -> (current: Int, target: Int, done: Bool, claimed: Bool) {
        let target = DailyChallenge.named(kind)?.goal ?? 0
        let current = min(dailyProgress[kind.rawValue] ?? 0, target)
        return (current, target, target > 0 && current >= target, dailyClaimed.contains(kind.rawValue))
    }

    /// 받을 수 있는(달성했고 아직 미수령) 일일 보상 개수 — 진입 버튼 배지/헤더용.
    var dailyClaimableCount: Int {
        todaysChallenges().filter { let s = dailyState($0.kind); return s.done && !s.claimed }.count
    }

    /// 일일 미션 진행도를 올린다 — 오늘 뽑힌 미션에 그 kind가 있을 때만 누적·저장한다(없으면 무시).
    /// 통계가 바뀌는 게임 이벤트(클리어·대전 승·황금지뢰·뽑기·협동)에서 호출한다.
    private func bumpDaily(_ kind: DailyKind, by amount: Int = 1) {
        rollOverDailyIfNeeded()
        guard amount > 0,
              DailyChallenge.forDay(Self.todayKey()).contains(where: { $0.kind == kind }) else { return }
        dailyProgress[kind.rawValue, default: 0] += amount
        defaults.set(dailyProgress, forKey: Keys.dailyProgress)
    }

    /// 일일 미션 보상 수령 — 달성했고 미수령이면 코인을 주고 수령 처리한다. 받은 코인을 돌려준다(불가면 nil).
    @discardableResult
    func claimDaily(_ kind: DailyKind) -> Int? {
        rollOverDailyIfNeeded()
        let s = dailyState(kind)
        guard s.done, !s.claimed, let reward = DailyChallenge.named(kind)?.reward else { return nil }
        dailyClaimed.insert(kind.rawValue)
        defaults.set(Array(dailyClaimed), forKey: Keys.dailyClaimed)
        addCoins(reward)   // 저장 + (연동 시) 클라우드 백업은 addCoins가 처리
        return reward
    }

    /// 날짜("yyyy-MM-dd")가 바뀌었으면 오늘 진행/수령을 비운다(미션도 새로 뽑힌다).
    private func rollOverDailyIfNeeded() {
        let today = Self.todayKey()
        guard dailyDay != today else { return }
        dailyDay = today
        dailyProgress = [:]
        dailyClaimed = []
        defaults.set(dailyDay, forKey: Keys.dailyDay)
        defaults.set(dailyProgress, forKey: Keys.dailyProgress)
        defaults.set(Array(dailyClaimed), forKey: Keys.dailyClaimed)
    }

    /// 날짜("yyyy-MM-dd")가 바뀌었으면 오늘 시청 횟수를 0으로 리셋한다.
    private func rollOverAdDayIfNeeded() {
        let today = Self.todayKey()
        guard adRewardDay != today else { return }
        adRewardDay = today
        adsWatchedToday = 0
        defaults.set(adRewardDay, forKey: Keys.adRewardDay)
        defaults.set(adsWatchedToday, forKey: Keys.adsWatchedToday)
    }

    /// 기기 로컬 시간 기준 오늘 날짜 키("yyyy-MM-dd").
    private static func todayKey() -> String {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = .current
        let c = cal.dateComponents([.year, .month, .day], from: Date())
        return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }

    // MARK: - 조회

    /// 난이도별 내 최고 기록(초). 없으면 nil.
    func bestLocal(_ d: Difficulty) -> Int? {
        localRecords.filter { $0.difficulty == d.rawValue }.map(\.timeSec).min()
    }

    /// 난이도별 내 클리어 횟수.
    func countLocal(_ d: Difficulty) -> Int {
        localRecords.filter { $0.difficulty == d.rawValue }.count
    }

    /// 난이도별 내 최근 기록(최신순).
    func recentLocal(_ d: Difficulty, limit: Int = 10) -> [ScoreEntry] {
        Array(localRecords
            .filter { $0.difficulty == d.rawValue }
            .sorted { $0.date > $1.date }
            .prefix(limit))
    }

    // MARK: - 기록

    /// 솔로 클리어 1건 기록 — 로컬 저장 + (개인 신기록이면) 온라인 갱신. 새 개인 최고면 true.
    @discardableResult
    func recordSolo(difficulty: Difficulty, timeSec: Int) -> Bool {
        let prevBest = bestLocal(difficulty)
        let isBest = prevBest == nil || timeSec < prevBest!
        let entry = ScoreEntry(name: nickname, difficulty: difficulty.rawValue,
                               timeSec: timeSec, deviceId: deviceId, title: equippedTitleName)
        localRecords.append(entry)
        trim()
        persist()
        backupIfLinked()
        if isBest { online.submitBest(entry) }   // 신기록만 온라인 반영(쓰기 절약 + 1인 1행 유지)
        if isBest { GameCenterService.shared.submitSoloTime(timeSec, difficulty: difficulty) }
        bumpDaily(.clears)
        refreshAchievements()
        reportSoloAchievements()
        return isBest
    }

    /// 아이템(자동깃발)을 하나도 쓰지 않고 고급/최고급을 솔로 클리어했을 때 호출 — 난이도별 누적 카운터를 올리고 업적을 갱신한다.
    /// 초급·중급은 대상이 아니다(난이도로 방어). 기본(솔로) 모드에서만 호출된다.
    func recordNoItemHardClear(_ d: Difficulty) {
        switch d {
        case .expert:
            noItemExpertClears += 1
            defaults.set(noItemExpertClears, forKey: Keys.noItemExpertClears)
        case .ultimate:
            noItemUltimateClears += 1
            defaults.set(noItemUltimateClears, forKey: Keys.noItemUltimateClears)
        case .beginner, .intermediate:
            return   // 대상 아님
        }
        refreshAchievements()
        backupIfLinked()
    }

    // MARK: - Game Center 업적/동기화 (자체 랭킹과 병행)

    /// 솔로 클리어 관련 업적 보고 — 첫 클리어, 모든 난이도 클리어.
    private func reportSoloAchievements() {
        let gc = GameCenterService.shared
        let cleared = Difficulty.allCases.filter { bestLocal($0) != nil }
        if !cleared.isEmpty { gc.reportAchievement(GameCenterService.AchievementID.firstClear, percent: 100) }
        let allCount = Difficulty.allCases.count
        gc.reportAchievement(GameCenterService.AchievementID.clearAll,
                             percent: Double(cleared.count) / Double(allCount) * 100)
    }

    /// 대전 승수 관련 업적 보고 — 첫 승, 50승, 100승(진행도 포함).
    private func reportRaceWinAchievements() {
        let gc = GameCenterService.shared
        if raceWins >= 1 { gc.reportAchievement(GameCenterService.AchievementID.firstWin, percent: 100) }
        gc.reportAchievement(GameCenterService.AchievementID.wins50,  percent: min(100, Double(raceWins) / 50 * 100))
        gc.reportAchievement(GameCenterService.AchievementID.wins100, percent: min(100, Double(raceWins) / 100 * 100))
    }

    /// 인증 직후 호출 — 현재 누적 기록 전체를 Game Center로 한 번 밀어 넣는다(병행 동기화).
    func syncToGameCenter() {
        let gc = GameCenterService.shared
        for d in Difficulty.allCases {
            if let best = bestLocal(d) { gc.submitSoloTime(best, difficulty: d) }
        }
        gc.submitRaceWins(raceWins)
        reportSoloAchievements()
        reportRaceWinAchievements()
    }

    /// "너에게 닿기를"(협동) 한 판 성공 기록 — 로컬 최고 갱신 + (개인 신기록이면) 온라인 반영. 새 최고면 true.
    /// 협동이라 승/패 전적(raceWins…)은 건드리지 않고, "만나기까지 걸린 시간"만 기록한다.
    @discardableResult
    func recordTouch(timeSec: Int) -> Bool {
        guard timeSec > 0 else { return false }
        touchClears += 1                                  // 성공할 때마다(신기록 여부와 무관) 누적
        defaults.set(touchClears, forKey: Keys.touchClears)
        bumpDaily(.touch)
        let isBest = touchBest == nil || timeSec < touchBest!
        if isBest {
            touchBest = timeSec
            defaults.set(timeSec, forKey: Keys.touchBest)
            online.submitTouchBest(name: nickname, timeSec: timeSec, deviceId: deviceId, title: equippedTitleName)
        }
        refreshAchievements()
        backupIfLinked()
        return isBest
    }

    /// 온라인 상위 기록 조회(난이도별, 빠른 순). 오프라인/미구성이면 빈 배열.
    func fetchOnline(_ d: Difficulty, limit: Int = 50) async -> [ScoreEntry] {
        (try? await online.top(difficulty: d, limit: limit)) ?? []
    }

    /// 협동("너에게 닿기를") 온라인 상위 기록(빠른 순). 오프라인/미구성이면 빈 배열.
    func fetchTouchOnline(limit: Int = 50) async -> [ScoreEntry] {
        (try? await online.topTouch(limit: limit)) ?? []
    }

    /// 협동 온라인 전체에서 내 최고 기록의 등수(1부터). 오프라인/미구성/기록 없음이면 nil.
    func touchOnlineRank() async -> Int? {
        guard let myBest = touchBest else { return nil }
        let list = await fetchTouchOnline(limit: 300)
        guard !list.isEmpty else { return nil }
        let faster = list.filter { $0.deviceId != deviceId && $0.timeSec < myBest }.count
        return faster + 1
    }

    /// 온라인 전체에서 내 최고 기록의 등수(1부터). 오프라인/미구성/기록 없음이면 nil.
    /// 내 행이 아직 서버에 반영되기 전이어도 정확하도록, "나보다 빠른 다른 기기 수 + 1"로 계산한다.
    func onlineRank(_ d: Difficulty) async -> Int? {
        guard let myBest = bestLocal(d) else { return nil }
        let list = await fetchOnline(d, limit: 300)
        guard !list.isEmpty else { return nil }
        let faster = list.filter { $0.deviceId != deviceId && $0.timeSec < myBest }.count
        return faster + 1
    }

    // MARK: - 클라우드 백업/복원 (Apple 연동 시)

    /// 연동돼 있으면 현재 로컬 상태를 클라우드에 백업한다(기록·닉네임 변경 훅에서 호출).
    private func backupIfLinked() {
        #if canImport(FirebaseAuth)
        guard let user = Auth.auth().currentUser,
              user.providerData.contains(where: { $0.providerID == "apple.com" }) else { return }
        let uid = user.uid
        Task { await backupToCloud(uid: uid) }
        #endif
    }

    /// 로컬 "내 정보"(닉네임·기록·전적)를 users/{uid}에 백업한다.
    func backupToCloud(uid: String) async {
        lastSyncedDeviceId = deviceId
        defaults.set(deviceId, forKey: Keys.lastSyncedDeviceId)
        let snapshot = UserBackupData(
            nickname: nickname,
            nicknameSetByUser: nicknameSetByUser,
            records: localRecords,
            raceWins: raceWins, raceLosses: raceLosses, raceDraws: raceDraws,
            coins: coins,
            ownedFlags: ownedFlags,
            ownedMegaphones: ownedMegaphones,
            ownedRadars: ownedRadars,
            ownedThemeIDs: Array(ownedThemeIDs),
            touchBest: touchBest,
            unlockedTitleIDs: Array(unlockedTitleIDs),
            equippedTitleID: equippedTitleID,
            goldenMinesFound: goldenMinesFound,
            gachaDraws: gachaDraws,
            gachaJackpots: gachaJackpots,
            bestWinStreak: bestWinStreak,
            touchClears: touchClears,
            noItemExpertClears: noItemExpertClears,
            noItemUltimateClears: noItemUltimateClears,
            lastSyncedDeviceId: deviceId)
        await backup.save(uid: uid, data: snapshot)
    }

    /// Apple 연동/계정 전환 직후 — 클라우드와 로컬을 머지하고 최신본을 다시 백업한다.
    /// - suggestedName: Apple이 최초 1회 제공한 이름(닉네임이 자동 생성명일 때만 1회 반영).
    func syncAfterLink(uid: String, suggestedName: String?) async {
        if let remote = await backup.load(uid: uid) {
            merge(remote)
        }
        if let suggestedName, !nicknameSetByUser {
            applyNicknameFromApple(suggestedName)
        }
        refreshAchievements(announce: false)   // 머지된 통계로 새로 충족된 업적을 조용히 해금
        await backupToCloud(uid: uid)
    }

    /// 클라우드 백업을 로컬과 머지한다(어느 기록도 잃지 않는 방향).
    private func merge(_ remote: UserBackupData) {
        isRestoring = true
        defer { isRestoring = false }

        // 기록: 로컬 ∪ 클라우드 합집합 — (난이도,시간,날짜초)로 중복 제거
        var seen = Set<String>()
        func dedupKey(_ e: ScoreEntry) -> String {
            "\(e.difficulty)|\(e.timeSec)|\(Int(e.date.timeIntervalSince1970))"
        }
        var union: [ScoreEntry] = []
        for e in localRecords + remote.records where seen.insert(dedupKey(e)).inserted {
            union.append(e)
        }
        localRecords = union
        trim()
        persist()

        // 전적·코인: 같은 기기 재로그인이면 max(2배 방지), 다른 기기면 합산
        if remote.lastSyncedDeviceId == deviceId {
            raceWins   = max(raceWins, remote.raceWins)
            raceLosses = max(raceLosses, remote.raceLosses)
            raceDraws  = max(raceDraws, remote.raceDraws)
            coins      = max(coins, remote.coins)
            ownedFlags = max(ownedFlags, remote.ownedFlags)
            ownedMegaphones = max(ownedMegaphones, remote.ownedMegaphones)
            ownedRadars = max(ownedRadars, remote.ownedRadars)
        } else {
            raceWins   += remote.raceWins
            raceLosses += remote.raceLosses
            raceDraws  += remote.raceDraws
            coins      += remote.coins
            ownedFlags += remote.ownedFlags
            ownedMegaphones += remote.ownedMegaphones
            ownedRadars += remote.ownedRadars
        }
        defaults.set(raceWins, forKey: Keys.wins)
        defaults.set(raceLosses, forKey: Keys.losses)
        defaults.set(raceDraws, forKey: Keys.draws)
        defaults.set(coins, forKey: Keys.coins)
        defaults.set(ownedFlags, forKey: Keys.ownedFlags)
        defaults.set(ownedMegaphones, forKey: Keys.ownedMegaphones)
        defaults.set(ownedRadars, forKey: Keys.ownedRadars)

        // 색상 테마: 영구 해금이므로 기기와 무관하게 합집합(어느 쪽에서 산 것도 잃지 않게). classic은 항상 포함.
        ownedThemeIDs.formUnion(remote.ownedThemeIDs)
        ownedThemeIDs.insert("classic")
        persistThemes()

        // 칭호: 영구 해금이라 기기와 무관하게 합집합(업적/구매 어느 것도 잃지 않게). 스타터는 항상 포함.
        unlockedTitleIDs.formUnion(remote.unlockedTitleIDs)
        unlockedTitleIDs.formUnion(Title.starterIDs)
        persistTitles()
        // 장착 칭호: 로컬이 비어 있고 remote가 보유 중인 칭호를 장착했으면 그걸 채택.
        if equippedTitleID == nil, let rid = remote.equippedTitleID, unlockedTitleIDs.contains(rid) {
            equippedTitleID = rid
            defaults.set(rid, forKey: Keys.equippedTitle)
        }
        // 업적 카운터: 코인/아이템과 동일 정책(같은 기기 max / 다른 기기 합산). bestWinStreak는 항상 max(최선값).
        if remote.lastSyncedDeviceId == deviceId {
            goldenMinesFound = max(goldenMinesFound, remote.goldenMinesFound)
            gachaDraws       = max(gachaDraws, remote.gachaDraws)
            gachaJackpots    = max(gachaJackpots, remote.gachaJackpots)
            touchClears      = max(touchClears, remote.touchClears)
            noItemExpertClears   = max(noItemExpertClears, remote.noItemExpertClears)
            noItemUltimateClears = max(noItemUltimateClears, remote.noItemUltimateClears)
        } else {
            goldenMinesFound += remote.goldenMinesFound
            gachaDraws       += remote.gachaDraws
            gachaJackpots    += remote.gachaJackpots
            touchClears      += remote.touchClears
            noItemExpertClears   += remote.noItemExpertClears
            noItemUltimateClears += remote.noItemUltimateClears
        }
        bestWinStreak = max(bestWinStreak, remote.bestWinStreak)
        defaults.set(goldenMinesFound, forKey: Keys.goldenMinesFound)
        defaults.set(gachaDraws, forKey: Keys.gachaDraws)
        defaults.set(gachaJackpots, forKey: Keys.gachaJackpots)
        defaults.set(bestWinStreak, forKey: Keys.bestWinStreak)
        defaults.set(touchClears, forKey: Keys.touchClears)
        defaults.set(noItemExpertClears, forKey: Keys.noItemExpertClears)
        defaults.set(noItemUltimateClears, forKey: Keys.noItemUltimateClears)

        // 협동 최고 기록: 기기와 무관하게 "더 빠른(작은) 쪽"을 남긴다(기록은 합산이 아니라 최선값).
        if let remoteTouch = remote.touchBest {
            let merged = Swift.min(touchBest ?? remoteTouch, remoteTouch)
            touchBest = merged
            defaults.set(merged, forKey: Keys.touchBest)
        }

        // 닉네임: 로컬을 사용자가 정했으면 유지, 아니면 클라우드의 사용자 설정명 채택
        if !nicknameSetByUser, remote.nicknameSetByUser, !remote.nickname.isEmpty {
            nickname = remote.nickname            // didSet은 isRestoring으로 가드됨
            nicknameSetByUser = true
            defaults.set(true, forKey: Keys.nicknameSetByUser)
            defaults.set(nickname, forKey: Keys.nickname)
        }
    }

    /// Apple 이름을 닉네임으로 1회 반영(사용자가 아직 직접 정하지 않았을 때만).
    private func applyNicknameFromApple(_ name: String) {
        isRestoring = true
        nickname = String(name.prefix(16))        // didSet 가드 중 — 아래에서 수동 persist
        isRestoring = false
        nicknameSetByUser = true
        defaults.set(true, forKey: Keys.nicknameSetByUser)
        defaults.set(nickname, forKey: Keys.nickname)
    }

    // MARK: - 계정 삭제

    /// 계정 삭제(회원탈퇴) 시 호출 — 로컬의 모든 개인 데이터를 지우고 첫 실행(새 사용자) 상태로 되돌린다.
    /// 새 기기 ID를 발급해 이전 랭킹 기록과 완전히 분리한다. 클라우드/인증 삭제는 `AccountDeletionService`가 담당.
    func wipeLocalData() {
        isRestoring = true
        defer { isRestoring = false }

        // 새 기기 ID 발급(이전 랭킹 기록과 분리)
        let newId = UUID().uuidString
        defaults.set(newId, forKey: Keys.deviceId)
        deviceId = newId

        // 닉네임 초기화(자동 생성명으로)
        nickname = RankingStore.randomName()      // didSet은 isRestoring으로 가드됨 → 아래에서 수동 저장
        nicknameSetByUser = false
        defaults.set(nickname, forKey: Keys.nickname)
        defaults.set(false, forKey: Keys.nicknameSetByUser)

        // 기록·전적
        localRecords = []
        persist()
        raceWins = 0; raceLosses = 0; raceDraws = 0
        defaults.set(0, forKey: Keys.wins)
        defaults.set(0, forKey: Keys.losses)
        defaults.set(0, forKey: Keys.draws)
        touchBest = nil
        defaults.set(0, forKey: Keys.touchBest)

        // 경제(코인·아이템) — 새 사용자 시작 지급으로 리셋
        coins = Self.startingCoins
        defaults.set(coins, forKey: Keys.coins)
        defaults.set(true, forKey: Keys.startGranted)
        ownedFlags = Self.startingFlags
        defaults.set(ownedFlags, forKey: Keys.ownedFlags)
        defaults.set(true, forKey: Keys.starterFlagsGranted)
        ownedMegaphones = Self.startingMegaphones
        defaults.set(ownedMegaphones, forKey: Keys.ownedMegaphones)
        defaults.set(true, forKey: Keys.starterMegaphonesGranted)
        ownedRadars = Self.startingRadars
        defaults.set(ownedRadars, forKey: Keys.ownedRadars)
        defaults.set(true, forKey: Keys.starterRadarsGranted)
        // 색상 테마: 기본만 남기고 적용 테마도 클래식으로 되돌린다.
        ownedThemeIDs = ["classic"]
        persistThemes()
        AppThemeManager.shared.selectedID = "classic"

        // 칭호·업적: 스타터만 남기고 초기화
        unlockedTitleIDs = Title.starterIDs
        persistTitles()
        equippedTitleID = nil
        defaults.set("", forKey: Keys.equippedTitle)
        goldenMinesFound = 0; defaults.set(0, forKey: Keys.goldenMinesFound)
        gachaDraws = 0;       defaults.set(0, forKey: Keys.gachaDraws)
        gachaJackpots = 0;    defaults.set(0, forKey: Keys.gachaJackpots)
        bestWinStreak = 0;    defaults.set(0, forKey: Keys.bestWinStreak)
        currentWinStreak = 0; defaults.set(0, forKey: Keys.currentWinStreak)
        touchClears = 0;      defaults.set(0, forKey: Keys.touchClears)
        noItemExpertClears = 0;   defaults.set(0, forKey: Keys.noItemExpertClears)
        noItemUltimateClears = 0; defaults.set(0, forKey: Keys.noItemUltimateClears)

        // 일일 도전과제: 오늘치를 비우고 새로 시작(dailyDay를 비우면 rollOver가 진행/수령을 리셋·저장)
        dailyDay = ""
        rollOverDailyIfNeeded()

        // 광고/동기화 상태
        adsWatchedToday = 0
        defaults.set(0, forKey: Keys.adsWatchedToday)
        lastSyncedDeviceId = ""
        defaults.set("", forKey: Keys.lastSyncedDeviceId)
    }

    // MARK: - 내부

    /// 난이도별 최근 50개만 유지(무한 증가 방지).
    private func trim() {
        var kept: [ScoreEntry] = []
        for d in Difficulty.allCases {
            kept += localRecords
                .filter { $0.difficulty == d.rawValue }
                .sorted { $0.date > $1.date }
                .prefix(50)
        }
        localRecords = kept
    }

    private func persist() {
        if let data = try? JSONEncoder().encode(localRecords) {
            defaults.set(data, forKey: Keys.records)
        }
    }

    static func randomName() -> String {
        let base = ["지뢰왕", "폭탄해체가", "깃발장인", "마인스위퍼", "스피드러너", "9초컷"].randomElement()!
        return "\(base)\(Int.random(in: 10...99))"
    }
}

/// 온라인 랭킹(Firestore `scores` 컬렉션). Firebase SDK가 없으면 전부 no-op이라 오프라인 빌드에 영향이 없다.
/// 문서 ID = "<deviceId>_<난이도>" 로 두어 한 기기당 난이도별 1행(최고 기록)만 유지한다.
@MainActor
final class RankingService {
    #if canImport(FirebaseFirestore)
    // FirebaseMatchService와 동일한 명명된 DB를 사용한다.
    private let db = Firestore.firestore(database: "mineappdatabase")
    private let collection = "scores"
    // 협동("너에게 닿기를")은 난이도 개념이 없어 별도 컬렉션에 둔다(난이도 랭킹과 섞이지 않게).
    private let touchCollection = "touchScores"

    /// 보안 규칙(auth != null)을 만족시키기 위해 모든 읽기/쓰기 전에 익명 로그인을 보장한다.
    /// 앱 시작 시 미리 로그인하지만(AppDelegate), 빠른 클리어/느린 네트워크로 아직이면 여기서 기다린다.
    private func ensureSignedIn() async throws {
        #if canImport(FirebaseAuth)
        if Auth.auth().currentUser == nil {
            _ = try await Auth.auth().signInAnonymously()
        }
        #endif
    }

    /// 개인 신기록을 1인 1행으로 갱신(upsert).
    /// 로그인 보장 후 비동기로 쓴다. 실패하면(규칙/네트워크) 조용히 삼키지 않고 로그를 남긴다.
    func submitBest(_ e: ScoreEntry) {
        let docId = "\(e.deviceId)_\(e.difficulty)"
        Task {
            do {
                try await ensureSignedIn()
                try await db.collection(collection).document(docId).setData([
                    "name": e.name,
                    "title": e.title,
                    "difficulty": e.difficulty,
                    "timeSec": e.timeSec,
                    "deviceId": e.deviceId,
                    "createdAt": FieldValue.serverTimestamp()
                ], merge: true)
            } catch {
                print("랭킹 제출 실패(\(docId)): \(error)")
            }
        }
    }

    /// 난이도별 상위 기록(빠른 순).
    /// difficulty 단일 equality만 쓰고(복합 색인 불필요) 시간 정렬은 클라이언트에서 한다.
    func top(difficulty d: Difficulty, limit: Int) async throws -> [ScoreEntry] {
        try await ensureSignedIn()
        let snap = try await db.collection(collection)
            .whereField("difficulty", isEqualTo: d.rawValue)
            .limit(to: 300)
            .getDocuments()
        let all: [ScoreEntry] = snap.documents.compactMap { doc in
            guard let name = doc.get("name") as? String,
                  let diff = doc.get("difficulty") as? String,
                  let time = (doc.get("timeSec") as? NSNumber)?.intValue else { return nil }
            let device = doc.get("deviceId") as? String ?? ""
            let ts = (doc.get("createdAt") as? Timestamp)?.dateValue() ?? Date()
            let title = doc.get("title") as? String ?? ""
            return ScoreEntry(id: doc.documentID, name: name, difficulty: diff,
                              timeSec: time, date: ts, deviceId: device, title: title)
        }
        return Array(all.sorted { $0.timeSec < $1.timeSec }.prefix(limit))
    }

    /// 협동("너에게 닿기를") 개인 최고 기록을 1기기 1행으로 갱신(upsert). 문서 ID = deviceId.
    func submitTouchBest(name: String, timeSec: Int, deviceId: String, title: String) {
        let docId = deviceId
        Task {
            do {
                try await ensureSignedIn()
                try await db.collection(touchCollection).document(docId).setData([
                    "name": name,
                    "title": title,
                    "timeSec": timeSec,
                    "deviceId": deviceId,
                    "createdAt": FieldValue.serverTimestamp()
                ], merge: true)
            } catch {
                print("협동 랭킹 제출 실패(\(docId)): \(error)")
            }
        }
    }

    /// 협동 상위 기록(빠른 순). 정렬은 클라이언트에서 한다(색인 불필요).
    func topTouch(limit: Int) async throws -> [ScoreEntry] {
        try await ensureSignedIn()
        let snap = try await db.collection(touchCollection)
            .limit(to: 300)
            .getDocuments()
        let all: [ScoreEntry] = snap.documents.compactMap { doc in
            guard let name = doc.get("name") as? String,
                  let time = (doc.get("timeSec") as? NSNumber)?.intValue else { return nil }
            let device = doc.get("deviceId") as? String ?? ""
            let ts = (doc.get("createdAt") as? Timestamp)?.dateValue() ?? Date()
            let title = doc.get("title") as? String ?? ""
            return ScoreEntry(id: doc.documentID, name: name, difficulty: "touch",
                              timeSec: time, date: ts, deviceId: device, title: title)
        }
        return Array(all.sorted { $0.timeSec < $1.timeSec }.prefix(limit))
    }
    #else
    func submitBest(_ e: ScoreEntry) {}
    func top(difficulty d: Difficulty, limit: Int) async throws -> [ScoreEntry] { [] }
    func submitTouchBest(name: String, timeSec: Int, deviceId: String, title: String) {}
    func topTouch(limit: Int) async throws -> [ScoreEntry] { [] }
    #endif
}

// MARK: - 내 정보 클라우드 백업

/// users/{uid}에 저장하는 "내 정보" 백업 페이로드.
struct UserBackupData {
    var nickname: String
    var nicknameSetByUser: Bool
    var records: [ScoreEntry]
    var raceWins: Int
    var raceLosses: Int
    var raceDraws: Int
    var coins: Int
    var ownedFlags: Int            // 보유 자동깃발 수.
    var ownedMegaphones: Int       // 보유 확성기 수(‘너에게 닿기를’ 전용).
    var ownedRadars: Int           // 보유 레이더 수(솔로·대전 전용).
    var ownedThemeIDs: [String]    // 구매한 색상 테마 id 목록.
    var touchBest: Int?            // "너에게 닿기를"(협동) 최고 기록(초). 없으면 nil.
    var unlockedTitleIDs: [String] // 보유(해금·구매)한 칭호 id 목록.
    var equippedTitleID: String?   // 장착 칭호 id. 없으면 nil.
    var goldenMinesFound: Int      // 황금지뢰 누적 발견 수.
    var gachaDraws: Int            // 뽑기 누적 횟수.
    var gachaJackpots: Int         // x3 뽑기 잭팟 누적 횟수.
    var bestWinStreak: Int         // 대전 최고 연승.
    var touchClears: Int           // 협동 누적 성공 횟수.
    var noItemExpertClears: Int = 0    // 아이템 없이 고급 클리어 누적(구버전 백업엔 없어 기본 0).
    var noItemUltimateClears: Int = 0  // 아이템 없이 최고급 클리어 누적(구버전 백업엔 없어 기본 0).
    var lastSyncedDeviceId: String
}

/// Apple 연동 사용자의 "내 정보" 백업/복원(Firestore `users/{uid}`).
/// scores와 동일한 명명 DB를 쓰며, Firebase SDK가 없으면 전부 no-op.
@MainActor
final class UserBackupService {
    #if canImport(FirebaseFirestore)
    private let db = Firestore.firestore(database: "mineappdatabase")
    private let collection = "users"
    private static let schemaVersion = 1
    #endif

    /// 로컬 스냅샷을 users/{uid}에 병합 저장한다.
    func save(uid: String, data: UserBackupData) async {
        #if canImport(FirebaseFirestore)
        let records: [[String: Any]] = data.records.map {
            ["id": $0.id, "name": $0.name, "difficulty": $0.difficulty,
             "timeSec": $0.timeSec, "date": $0.date.timeIntervalSince1970]
        }
        do {
            try await db.collection(collection).document(uid).setData([
                "nickname": data.nickname,
                "nicknameSetByUser": data.nicknameSetByUser,
                "records": records,
                "raceWins": data.raceWins,
                "raceLosses": data.raceLosses,
                "raceDraws": data.raceDraws,
                "coins": data.coins,
                "ownedFlags": data.ownedFlags,
                "ownedMegaphones": data.ownedMegaphones,
                "ownedRadars": data.ownedRadars,
                "ownedThemeIDs": data.ownedThemeIDs,
                "touchBest": data.touchBest ?? 0,   // 0 = 미기록(로드 시 nil로 환원)
                "unlockedTitleIDs": data.unlockedTitleIDs,
                "equippedTitleID": data.equippedTitleID ?? "",   // "" = 미착용(로드 시 nil로 환원)
                "goldenMinesFound": data.goldenMinesFound,
                "gachaDraws": data.gachaDraws,
                "gachaJackpots": data.gachaJackpots,
                "bestWinStreak": data.bestWinStreak,
                "touchClears": data.touchClears,
                "noItemExpertClears": data.noItemExpertClears,
                "noItemUltimateClears": data.noItemUltimateClears,
                "lastSyncedDeviceId": data.lastSyncedDeviceId,
                "schemaVersion": Self.schemaVersion,
                "updatedAt": FieldValue.serverTimestamp()
            ], merge: true)
        } catch {
            print("내 정보 백업 실패(\(uid)): \(error)")
        }
        #endif
    }

    /// users/{uid}를 읽어 백업 데이터로 만든다. 문서가 없거나 오류면 nil.
    func load(uid: String) async -> UserBackupData? {
        #if canImport(FirebaseFirestore)
        do {
            let snap = try await db.collection(collection).document(uid).getDocument()
            guard snap.exists, let d = snap.data() else { return nil }
            let rawRecords = d["records"] as? [[String: Any]] ?? []
            let records: [ScoreEntry] = rawRecords.compactMap { r in
                guard let name = r["name"] as? String,
                      let difficulty = r["difficulty"] as? String,
                      let timeSec = (r["timeSec"] as? NSNumber)?.intValue else { return nil }
                let id = r["id"] as? String ?? UUID().uuidString
                let date = Date(timeIntervalSince1970: (r["date"] as? NSNumber)?.doubleValue ?? 0)
                return ScoreEntry(id: id, name: name, difficulty: difficulty,
                                  timeSec: timeSec, date: date, deviceId: "")
            }
            let touch = (d["touchBest"] as? NSNumber)?.intValue ?? 0
            let equipped = d["equippedTitleID"] as? String ?? ""
            return UserBackupData(
                nickname: d["nickname"] as? String ?? "",
                nicknameSetByUser: d["nicknameSetByUser"] as? Bool ?? false,
                records: records,
                raceWins: (d["raceWins"] as? NSNumber)?.intValue ?? 0,
                raceLosses: (d["raceLosses"] as? NSNumber)?.intValue ?? 0,
                raceDraws: (d["raceDraws"] as? NSNumber)?.intValue ?? 0,
                coins: (d["coins"] as? NSNumber)?.intValue ?? 0,
                ownedFlags: (d["ownedFlags"] as? NSNumber)?.intValue ?? 0,
                ownedMegaphones: (d["ownedMegaphones"] as? NSNumber)?.intValue ?? 0,
                ownedRadars: (d["ownedRadars"] as? NSNumber)?.intValue ?? 0,
                ownedThemeIDs: d["ownedThemeIDs"] as? [String] ?? ["classic"],
                touchBest: touch > 0 ? touch : nil,
                unlockedTitleIDs: d["unlockedTitleIDs"] as? [String] ?? [],
                equippedTitleID: equipped.isEmpty ? nil : equipped,
                goldenMinesFound: (d["goldenMinesFound"] as? NSNumber)?.intValue ?? 0,
                gachaDraws: (d["gachaDraws"] as? NSNumber)?.intValue ?? 0,
                gachaJackpots: (d["gachaJackpots"] as? NSNumber)?.intValue ?? 0,
                bestWinStreak: (d["bestWinStreak"] as? NSNumber)?.intValue ?? 0,
                touchClears: (d["touchClears"] as? NSNumber)?.intValue ?? 0,
                noItemExpertClears: (d["noItemExpertClears"] as? NSNumber)?.intValue ?? 0,
                noItemUltimateClears: (d["noItemUltimateClears"] as? NSNumber)?.intValue ?? 0,
                lastSyncedDeviceId: d["lastSyncedDeviceId"] as? String ?? "")
        } catch {
            print("내 정보 복원 읽기 실패(\(uid)): \(error)")
            return nil
        }
        #else
        return nil
        #endif
    }
}
