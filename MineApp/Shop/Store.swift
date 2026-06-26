import Foundation
import StoreKit

/// 인앱결제(StoreKit 2) — 소모성 코인 패키지 구매.
///
/// 상품 카탈로그와 지급 코인 수는 `CoinPack.all`이 단일 출처다(상품 ID → 코인 매핑).
/// 구매가 검증되면 `RankingStore.addCoins()`로 코인을 지급하고 트랜잭션을 종료(finish)한다.
/// 같은 트랜잭션을 두 번 지급하지 않도록 처리한 트랜잭션 ID를 기록한다(소모성이라 복원은 불필요).
@MainActor
final class IAPStore: ObservableObject {
    static let shared = IAPStore()

    /// 불러온 상품(가격 표시·구매용). CoinPack.all 정의 순서.
    @Published private(set) var products: [Product] = []
    /// 상품 로딩 중.
    @Published private(set) var isLoading = false

    private var updatesTask: Task<Void, Never>?
    /// 이미 지급한 트랜잭션 ID(중복 지급 방지) 저장 키.
    private let processedKey = "iap.processedTransactionIDs"

    private init() {}

    /// 앱 시작 시 호출 — 트랜잭션 리스너 시작 + 미완 트랜잭션 처리 + 상품 로드.
    func start() {
        guard updatesTask == nil else { return }
        updatesTask = listenForTransactions()
        Task {
            await loadProducts()
            await processUnfinished()
        }
    }

    /// 상품 ID로 불러온 상품을 찾는다.
    func product(for id: String) -> Product? { products.first { $0.id == id } }

    /// App Store에서 상품 정보를 불러온다(가격은 사용자 지역 통화로 자동).
    func loadProducts() async {
        isLoading = true
        defer { isLoading = false }
        let ids = Set(CoinPack.all.map(\.id))
        do {
            let fetched = try await Product.products(for: ids)
            // CoinPack.all 정의 순서로 정렬해 보여준다.
            products = CoinPack.all.compactMap { pack in fetched.first { $0.id == pack.id } }
        } catch {
            print("[IAP] 상품 로드 실패: \(error)")
        }
    }

    enum PurchaseResult {
        case success(coins: Int)
        case pending          // 승인 대기(가족 공유 'Ask to Buy' 등)
        case cancelled
        case failed(String)
    }

    /// 상품을 구매한다. 성공하면 코인을 지급하고 지급한 코인 수를 돌려준다.
    func purchase(_ product: Product) async -> PurchaseResult {
        do {
            let result = try await product.purchase()
            switch result {
            case .success(let verification):
                let transaction = try checkVerified(verification)
                let coins = grant(transaction)
                await transaction.finish()
                return .success(coins: coins)
            case .userCancelled:
                return .cancelled
            case .pending:
                return .pending
            @unknown default:
                return .failed("알 수 없는 결과예요.")
            }
        } catch {
            return .failed(error.localizedDescription)
        }
    }

    // MARK: - 내부

    /// 외부(승인 대기 해제·다른 기기 구매 등)에서 도착하는 트랜잭션을 처리한다.
    private func listenForTransactions() -> Task<Void, Never> {
        Task { [weak self] in
            for await update in Transaction.updates {
                guard let self else { continue }
                guard let transaction = try? self.checkVerified(update) else { continue }
                _ = self.grant(transaction)
                await transaction.finish()
            }
        }
    }

    /// 앱 시작 시 미완(중단·승인 대기 후 승인) 트랜잭션을 마저 지급한다.
    private func processUnfinished() async {
        for await result in Transaction.unfinished {
            guard let transaction = try? checkVerified(result) else { continue }
            _ = grant(transaction)
            await transaction.finish()
        }
    }

    /// 트랜잭션에 해당하는 코인을 1회만 지급한다(중복 지급 방지). 지급한 코인 수를 돌려준다.
    @discardableResult
    private func grant(_ transaction: Transaction) -> Int {
        var processed = Set(UserDefaults.standard.array(forKey: processedKey) as? [String] ?? [])
        let key = String(transaction.id)
        guard !processed.contains(key) else { return 0 }   // 이미 지급함
        let coins = Self.coins(for: transaction.productID)
        if coins > 0 { RankingStore.shared.addCoins(coins) }
        RankingStore.shared.recordIAPPurchase()   // 후원 칭호(첫 결제) 평가용 — 새 트랜잭션당 1회
        processed.insert(key)
        UserDefaults.standard.set(Array(processed), forKey: processedKey)
        return coins
    }

    private func checkVerified<T>(_ result: VerificationResult<T>) throws -> T {
        switch result {
        case .unverified(_, let error): throw error
        case .verified(let safe):       return safe
        }
    }

    /// 상품 ID → 지급 코인 수(CoinPack 카탈로그 기준).
    static func coins(for productID: String) -> Int {
        CoinPack.all.first { $0.id == productID }?.totalCoins ?? 0
    }
}
