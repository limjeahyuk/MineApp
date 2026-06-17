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

    var diff: Difficulty? { Difficulty(rawValue: difficulty) }
}

/// 로컬 개인 기록 + 닉네임 보관 + 온라인 랭킹 제출/조회 중계.
/// - 로컬: 난이도별 모든 솔로 클리어를 UserDefaults에 저장(최고/최근 계산).
/// - 온라인: 개인 신기록일 때만 Firestore에 1인 1행(난이도별)으로 갱신한다.
@MainActor
final class RankingStore: ObservableObject {
    static let shared = RankingStore()

    @Published var nickname: String {
        didSet { defaults.set(nickname, forKey: Keys.nickname) }
    }
    @Published private(set) var localRecords: [ScoreEntry] = []

    /// 대전 누적 전적 (승/패/무). UserDefaults에 보관.
    @Published private(set) var raceWins: Int = 0
    @Published private(set) var raceLosses: Int = 0
    @Published private(set) var raceDraws: Int = 0

    let deviceId: String
    private let online = RankingService()
    private let defaults = UserDefaults.standard

    private enum Keys {
        static let nickname = "ranking.nickname"
        static let deviceId = "ranking.deviceId"
        static let records  = "ranking.localRecords"
        static let wins     = "ranking.raceWins"
        static let losses   = "ranking.raceLosses"
        static let draws    = "ranking.raceDraws"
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

    /// 대전 한 판 결과 기록 (승/패/무).
    func recordRace(_ result: RaceResult) {
        switch result {
        case .win:  raceWins += 1;   defaults.set(raceWins, forKey: Keys.wins)
        case .lose: raceLosses += 1; defaults.set(raceLosses, forKey: Keys.losses)
        case .draw: raceDraws += 1;  defaults.set(raceDraws, forKey: Keys.draws)
        }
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
                               timeSec: timeSec, deviceId: deviceId)
        localRecords.append(entry)
        trim()
        persist()
        if isBest { online.submitBest(entry) }   // 신기록만 온라인 반영(쓰기 절약 + 1인 1행 유지)
        return isBest
    }

    /// 온라인 상위 기록 조회(난이도별, 빠른 순). 오프라인/미구성이면 빈 배열.
    func fetchOnline(_ d: Difficulty, limit: Int = 50) async -> [ScoreEntry] {
        (try? await online.top(difficulty: d, limit: limit)) ?? []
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
            return ScoreEntry(id: doc.documentID, name: name, difficulty: diff,
                              timeSec: time, date: ts, deviceId: device)
        }
        return Array(all.sorted { $0.timeSec < $1.timeSec }.prefix(limit))
    }
    #else
    func submitBest(_ e: ScoreEntry) {}
    func top(difficulty d: Difficulty, limit: Int) async throws -> [ScoreEntry] { [] }
    #endif
}
