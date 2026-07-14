import Foundation
import Combine
#if canImport(FirebaseFirestore)
import FirebaseFirestore
#endif
#if canImport(FirebaseAuth)
import FirebaseAuth
#endif

// MARK: - 모델

/// 운영 선물 한 건. Firestore `mailGifts` 컬렉션의 문서 1:1과 대응한다.
/// 작성은 Firebase Console에서 직접(어드민), 앱은 읽기만 하고 "받기"로 로컬에 지급한다.
/// 코인이 로컬(UserDefaults) 자산이라 서버가 잔액을 직접 못 올리므로,
/// 우편함에 선물을 올려두고 → 앱이 읽어서 지급 → 로컬에 수령 표시하는 구조다.
struct MailGift: Identifiable, Equatable {
    let id: String
    let title: String
    let body: String
    let date: Date
    let coins: Int
    let flags: Int          // 자동깃발 지급 수.
    let megaphones: Int     // 확성기 지급 수.
    let radars: Int         // 레이더 지급 수.
    let expiresAt: Date?    // 만료 시각(지나면 목록에서 숨김). 없으면 무기한.

    /// 목록에 표시할 날짜(yyyy.MM.dd).
    var dateText: String {
        let f = DateFormatter()
        f.dateFormat = "yyyy.MM.dd"
        f.locale = Locale(identifier: "ko_KR")
        return f.string(from: date)
    }

    /// 아직 만료되지 않았는지.
    func isAvailable(now: Date = Date()) -> Bool {
        guard let expiresAt else { return true }
        return now < expiresAt
    }

    /// "🪙 500 · 🚩 3" 같은 보상 요약 문자열(0인 항목은 생략).
    var rewardSummary: String {
        var parts: [String] = []
        if coins > 0 { parts.append("🪙 \(coins.formatted())") }
        if flags > 0 { parts.append("🚩 \(flags)") }
        if megaphones > 0 { parts.append("📢 \(megaphones)") }
        if radars > 0 { parts.append("📡 \(radars)") }
        return parts.joined(separator: " · ")
    }

    /// 지급할 보상이 하나라도 있는지.
    var hasReward: Bool { coins > 0 || flags > 0 || megaphones > 0 || radars > 0 }
}

// MARK: - Firestore 서비스

/// 선물 읽기 전용 서비스(Firestore `mailGifts`). Firebase SDK가 없으면 no-op이라 오프라인 빌드에 영향이 없다.
/// 보안 규칙: 읽기는 `auth != null` 허용, 쓰기는 차단(Console=admin만) — NoticeService와 동일.
@MainActor
final class MailService {
    #if canImport(FirebaseFirestore)
    private let db = Firestore.firestore(database: "mineappdatabase")
    private let collection = "mailGifts"

    /// 보안 규칙(auth != null)을 만족시키려 읽기 전에 익명 로그인을 보장한다(NoticeService와 동일).
    private func ensureSignedIn() async throws {
        #if canImport(FirebaseAuth)
        if Auth.auth().currentUser == nil {
            _ = try await Auth.auth().signInAnonymously()
        }
        #endif
    }

    /// 활성 선물 목록. isActive 단일 equality만 써서 복합 색인이 필요 없고, 정렬·만료 필터는 클라이언트에서 한다.
    /// 현재는 전체 대상(audience == "all") 선물만 취급한다.
    func fetchActive(limit: Int = 50) async throws -> [MailGift] {
        try await ensureSignedIn()
        let snap = try await db.collection(collection)
            .whereField("isActive", isEqualTo: true)
            .limit(to: limit)
            .getDocuments()
        let now = Date()
        let items: [MailGift] = snap.documents.compactMap { doc -> MailGift? in
            // 전체 대상만 표시(문서에 audience가 없으면 전체로 간주).
            let audience = doc.get("audience") as? String ?? "all"
            guard audience == "all" else { return nil }
            guard let title = doc.get("title") as? String else { return nil }
            let body = doc.get("body") as? String ?? ""
            let ts = (doc.get("createdAt") as? Timestamp)?.dateValue() ?? Date()
            let coins = doc.get("rewardCoins") as? Int ?? 0
            let flags = doc.get("rewardFlags") as? Int ?? 0
            let megaphones = doc.get("rewardMegaphones") as? Int ?? 0
            let radars = doc.get("rewardRadars") as? Int ?? 0
            let expiresAt = (doc.get("expiresAt") as? Timestamp)?.dateValue()
            let gift = MailGift(id: doc.documentID, title: title, body: body, date: ts,
                                coins: coins, flags: flags, megaphones: megaphones,
                                radars: radars, expiresAt: expiresAt)
            // 만료됐거나 보상이 아예 없는 문서는 숨긴다.
            guard gift.isAvailable(now: now), gift.hasReward else { return nil }
            return gift
        }
        // 최신순.
        return items.sorted { $0.date > $1.date }
    }
    #else
    func fetchActive(limit: Int = 50) async throws -> [MailGift] { [] }
    #endif
}

// MARK: - 스토어

/// 선물함 상태 보관소. 목록·수령 여부·안 받음 뱃지를 관리한다.
/// 수령 여부는 로컬(UserDefaults)에 gift id별로 기록해 한 번만 받게 한다.
@MainActor
final class MailStore: ObservableObject {
    static let shared = MailStore()

    /// 활성 선물 목록(최신순).
    @Published private(set) var gifts: [MailGift] = []
    /// 방금 수령한 선물 id(수령 애니메이션/피드백용). 다음 액션에서 nil로 되돌린다.
    @Published var justClaimedID: String? = nil

    private let service = MailService()
    private let defaults = UserDefaults.standard
    /// 이미 받은 선물 — 키 = prefix+id, 값 = true.
    private let claimedPrefix = "mail.claimed."

    private init() {}

    /// 받을 수 있는(아직 안 받은) 선물이 하나라도 있으면 true — 홈 뱃지에 쓴다.
    var hasUnclaimed: Bool {
        gifts.contains { !isClaimed($0.id) }
    }

    /// 안 받은 선물 개수(뱃지 숫자용).
    var unclaimedCount: Int {
        gifts.filter { !isClaimed($0.id) }.count
    }

    /// 특정 선물을 이미 받았는지.
    func isClaimed(_ id: String) -> Bool {
        defaults.bool(forKey: claimedPrefix + id)
    }

    /// 앱 시작 시 한 번, 그리고 선물함 진입 시 새로고침. 실패해도 조용히 로그만 남기고 기존 목록을 유지한다.
    func reload() async {
        do {
            gifts = try await service.fetchActive()
        } catch {
            print("선물함 로드 실패: \(error)")
        }
    }

    /// 선물 받기 — 아직 안 받았을 때만 보상을 지급하고 수령 표시한다.
    /// - Returns: 실제로 지급했으면 true(중복 탭/이미 받음이면 false).
    @discardableResult
    func claim(_ gift: MailGift) -> Bool {
        guard !isClaimed(gift.id) else { return false }
        RankingStore.shared.grantMailReward(coins: gift.coins, flags: gift.flags,
                                            megaphones: gift.megaphones, radars: gift.radars)
        defaults.set(true, forKey: claimedPrefix + gift.id)
        justClaimedID = gift.id
        objectWillChange.send()
        return true
    }
}
