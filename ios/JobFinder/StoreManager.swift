import Foundation
import StoreKit

@MainActor
final class StoreManager: ObservableObject {
    @Published private(set) var products: [Product] = []
    @Published private(set) var isPremium: Bool = UserDefaults.standard.bool(forKey: Persistence.Key.premium)
    @Published var isWorking = false
    @Published var message: String?

    private let ids: Set<String> = [Config.monthlyProductID, Config.lifetimeProductID]
    private var updatesTask: Task<Void, Never>?

    init() {
        updatesTask = Task { [weak self] in
            for await result in Transaction.updates {
                if case .verified(let transaction) = result { await transaction.finish() }
                await self?.refreshEntitlements()
            }
        }
    }

    deinit { updatesTask?.cancel() }

    func loadProducts() async {
        do {
            products = try await Product.products(for: ids).sorted { $0.price < $1.price }
        } catch {
            message = "Couldn't load prices. Check your connection and try again."
        }
    }

    func purchase(_ product: Product) async {
        isWorking = true
        defer { isWorking = false }
        do {
            switch try await product.purchase() {
            case .success(let verification):
                if case .verified(let transaction) = verification {
                    await transaction.finish()
                    await refreshEntitlements()
                } else {
                    message = "The purchase couldn't be verified."
                }
            case .pending:
                message = "Your purchase is waiting for approval."
            case .userCancelled:
                break
            @unknown default:
                break
            }
        } catch {
            message = error.localizedDescription
        }
    }

    func restore() async {
        isWorking = true
        defer { isWorking = false }
        do {
            try await AppStore.sync()
            await refreshEntitlements()
            message = isPremium ? "Premium restored." : "No previous purchases found for this Apple ID."
        } catch {
            message = error.localizedDescription
        }
    }

    func refreshEntitlements() async {
        var active = false
        for await result in Transaction.currentEntitlements {
            if case .verified(let t) = result, t.revocationDate == nil, ids.contains(t.productID) {
                active = true
            }
        }
        isPremium = active
        UserDefaults.standard.set(active, forKey: Persistence.Key.premium)
    }
}
