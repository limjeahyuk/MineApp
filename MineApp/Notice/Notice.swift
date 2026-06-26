import Foundation
import Combine
#if canImport(FirebaseFirestore)
import FirebaseFirestore
#endif
#if canImport(FirebaseAuth)
import FirebaseAuth
#endif

// MARK: - 모델

/// 운영 공지 한 건. Firestore `notices` 컬렉션의 문서 1:1과 대응한다.
/// 작성은 Firebase Console에서 직접(어드민), 앱은 읽기만 한다.
struct Notice: Identifiable, Equatable {
    let id: String
    let title: String
    let body: String
    let date: Date
    let pinned: Bool      // 목록 상단 고정 여부.
    let showPopup: Bool   // 시작 팝업으로 띄울지 여부.

    /// 목록·팝업에 표시할 날짜(yyyy.MM.dd).
    var dateText: String {
        let f = DateFormatter()
        f.dateFormat = "yyyy.MM.dd"
        f.locale = Locale(identifier: "ko_KR")
        return f.string(from: date)
    }
}

// MARK: - Firestore 서비스

/// 공지 읽기 전용 서비스(Firestore `notices`). Firebase SDK가 없으면 no-op이라 오프라인 빌드에 영향이 없다.
/// 보안 규칙: 읽기는 `auth != null` 허용, 쓰기는 차단(Console=admin만). 규칙은 RankingService와 동일한 명명 DB를 쓴다.
@MainActor
final class NoticeService {
    #if canImport(FirebaseFirestore)
    private let db = Firestore.firestore(database: "mineappdatabase")
    private let collection = "notices"

    /// 보안 규칙(auth != null)을 만족시키려 읽기 전에 익명 로그인을 보장한다(RankingService와 동일).
    private func ensureSignedIn() async throws {
        #if canImport(FirebaseAuth)
        if Auth.auth().currentUser == nil {
            _ = try await Auth.auth().signInAnonymously()
        }
        #endif
    }

    /// 활성 공지 목록. isActive 단일 equality만 써서 복합 색인이 필요 없고, 정렬은 클라이언트에서 한다.
    func fetchActive(limit: Int = 50) async throws -> [Notice] {
        try await ensureSignedIn()
        let snap = try await db.collection(collection)
            .whereField("isActive", isEqualTo: true)
            .limit(to: limit)
            .getDocuments()
        let items: [Notice] = snap.documents.compactMap { doc in
            guard let title = doc.get("title") as? String else { return nil }
            let body = doc.get("body") as? String ?? ""
            let ts = (doc.get("createdAt") as? Timestamp)?.dateValue() ?? Date()
            let pinned = doc.get("pinned") as? Bool ?? false
            let showPopup = doc.get("showPopup") as? Bool ?? false
            return Notice(id: doc.documentID, title: title, body: body,
                          date: ts, pinned: pinned, showPopup: showPopup)
        }
        // 고정 먼저, 그다음 최신순.
        return items.sorted { a, b in
            if a.pinned != b.pinned { return a.pinned && !b.pinned }
            return a.date > b.date
        }
    }
    #else
    func fetchActive(limit: Int = 50) async throws -> [Notice] { [] }
    #endif
}

// MARK: - 스토어

/// 공지 상태 보관소. 목록·시작 팝업·"오늘은 그만 보기"·읽음 표시를 관리한다.
@MainActor
final class NoticeStore: ObservableObject {
    static let shared = NoticeStore()

    /// 활성 공지 목록(고정 먼저, 최신순).
    @Published private(set) var notices: [Notice] = []
    /// 시작 팝업으로 띄울 공지. 없으면 nil.
    @Published var popup: Notice? = nil

    private let service = NoticeService()
    private let defaults = UserDefaults.standard
    /// "오늘은 그만 보기"로 막아 둔 공지 — 키 = prefix+id, 값 = "yyyy-MM-dd".
    private let dismissPrefix = "notice.dismissedToday."
    /// 목록을 마지막으로 본 시각(읽음 점 계산용).
    private let lastSeenKey = "notice.lastSeenDate"

    private init() {}

    /// 종(bell)에 안 읽은 공지 점을 띄울지 — 마지막으로 목록을 본 시각보다 새 공지가 있으면 true.
    var hasUnread: Bool {
        let last = defaults.object(forKey: lastSeenKey) as? Date ?? .distantPast
        return notices.contains { $0.date > last }
    }

    /// 앱 시작 시 한 번 — 공지를 불러오고 오늘 아직 안 막은 첫 팝업 공지를 고른다.
    func loadOnLaunch() async {
        await reload()
        popup = notices.first { $0.showPopup && !isDismissedToday($0.id) }
    }

    /// 목록 화면 진입 시 새로고침. 실패해도 조용히 로그만 남기고 기존 목록을 유지한다.
    func reload() async {
        do {
            notices = try await service.fetchActive()
        } catch {
            print("공지 로드 실패: \(error)")
        }
    }

    /// "오늘은 그만 보기" — 오늘 날짜를 저장해 오늘 동안 이 공지 팝업을 막는다.
    func dismissForToday(_ notice: Notice) {
        defaults.set(Self.todayKey(), forKey: dismissPrefix + notice.id)
        popup = nil
    }

    /// 그냥 닫기 — 이번 실행에서만 닫고, 다음 콜드 런치 때 다시 보일 수 있다.
    func dismissPopup() { popup = nil }

    /// 목록을 열었을 때 호출 — 가장 새 공지 시각을 읽음으로 저장해 점을 끈다.
    func markAllSeen() {
        guard let newest = notices.map(\.date).max() else { return }
        defaults.set(newest, forKey: lastSeenKey)
        objectWillChange.send()
    }

    private func isDismissedToday(_ id: String) -> Bool {
        defaults.string(forKey: dismissPrefix + id) == Self.todayKey()
    }

    private static func todayKey() -> String {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd"
        f.timeZone = .current
        return f.string(from: Date())
    }
}
