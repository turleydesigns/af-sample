import Foundation
import StoreKit

/// StoreKit 2: load the products named in app.json, buy, restore, and keep the current entitlement.
/// Works against ios/StoreKit/Products.storekit in the simulator (no Apple ID) and the sandbox on device.
/// RevenueCat is optional (app.json store.revenuecat); see RevenueCatSupport.swift.
/// Never use an em dash (U+2014) in this file.

/// Pure rule for whether a transaction still gives Pro (testable without StoreKit).
enum EntitlementRule {
    static func isActive(productID: String, knownIDs: [String], productType: String?, expirationDate: Date?,
                         revocationDate: Date?, now: Date) -> Bool {
        guard knownIDs.contains(productID), revocationDate == nil else { return false }
        switch productType {
        case "consumable":
            return false                       // consumables never unlock Pro on their own
        case "nonconsumable":
            return true
        default:
            guard let end = expirationDate else { return productType == "nonrenewing" ? false : true }
            return end > now
        }
    }

    /// The offline label for a product when StoreKit could not load (airplane mode, review sandbox hiccup).
    static func fallbackPriceLabel(_ p: AppConfig.Product) -> String {
        let suffix: String
        switch p.period {
        case "P1W": suffix = " / week"
        case "P1M": suffix = " / month"
        case "P3M": suffix = " / 3 months"
        case "P6M": suffix = " / 6 months"
        case "P1Y": suffix = " / year"
        default: suffix = ""
        }
        return "$\(p.price)\(suffix)"
    }
}

/// Free-tier limit, kept pure so tests pin it.
enum FreeTier {
    static func canAdd(currentCount: Int, isPro: Bool, limit: Int) -> Bool { isPro || currentCount < limit }
}

@MainActor
final class StoreService: ObservableObject {
    @Published private(set) var products: [Product] = []
    @Published private(set) var activeProductID: String?
    @Published private(set) var loadFailed = false
    @Published private(set) var busy = false
    @Published var lastError: String?

    let config: AppConfig
    private var updates: Task<Void, Never>?
    var now: () -> Date = { Date() }

    var isPro: Bool { activeProductID != nil || LaunchArgs.args.contains("-forcePro") }

    init(config: AppConfig = .shared) {
        self.config = config
        updates = Task { [weak self] in
            for await result in Transaction.updates {
                if case .verified(let t) = result { await t.finish() }
                await self?.refresh()
            }
        }
    }

    deinit { updates?.cancel() }

    func loadProducts() async {
        do {
            let loaded = try await Product.products(for: config.productIDs)
            // keep app.json order (the paywall shows the first product as the highlighted one)
            products = config.productIDs.compactMap { id in loaded.first { $0.id == id } }
            loadFailed = products.isEmpty
        } catch {
            loadFailed = true
        }
        await refresh()
    }

    func product(_ id: String) -> Product? { products.first { $0.id == id } }

    func refresh() async {
        var best: String?
        for await result in Transaction.currentEntitlements {
            guard case .verified(let t) = result else { continue }
            let type = config.product(t.productID)?.type
            if EntitlementRule.isActive(productID: t.productID, knownIDs: config.productIDs, productType: type,
                                        expirationDate: t.expirationDate, revocationDate: t.revocationDate, now: now()) {
                best = t.productID
            }
        }
        activeProductID = best
    }

    @discardableResult
    func purchase(_ product: Product) async -> Bool {
        lastError = nil
        busy = true
        defer { busy = false }
        Analytics.shared.track("purchase_started", ["product": product.id])
        do {
            switch try await product.purchase() {
            case .success(let verification):
                guard case .verified(let t) = verification else {
                    lastError = "The purchase could not be verified."
                    return false
                }
                await t.finish()
                await refresh()
                Analytics.shared.track("purchase_completed", ["product": product.id])
                return isPro
            case .pending:
                lastError = "Purchase pending approval. Pro unlocks when it is approved."
                return false
            case .userCancelled:
                Analytics.shared.track("purchase_cancelled", ["product": product.id])
                return false
            @unknown default:
                return false
            }
        } catch {
            lastError = "Could not complete the purchase. Try again or use Restore Purchases."
            return false
        }
    }

    @discardableResult
    func restore() async -> Bool {
        lastError = nil
        busy = true
        defer { busy = false }
        do {
            try await AppStore.sync()
            await refresh()
            if !isPro { lastError = "No active purchases were found for this Apple Account." }
            Analytics.shared.track("restore", ["found": isPro ? "1" : "0"])
            return isPro
        } catch {
            lastError = "Purchases could not be restored right now. Please try again."
            return false
        }
    }
}
