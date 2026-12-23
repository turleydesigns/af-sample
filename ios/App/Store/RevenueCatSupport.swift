import Foundation
#if canImport(RevenueCat)
import RevenueCat
#endif

/// Optional RevenueCat. Off by default: StoreKit 2 alone runs the paywall.
/// To turn it on for an app: set app.json store.revenuecat = true and store.revenuecatPublicKey (the public
/// "appl_" SDK key, safe to ship), then re-run `tools/new-app-sync` (or stamp with --revenuecat) so project.yml
/// pulls the RevenueCat Swift package. With the package present, purchases still go through StoreKit 2 and
/// RevenueCat observes them (purchasesAreCompletedBy: .myApp), so StoreService stays the single code path.
/// Never use an em dash (U+2014) in this file.
enum RevenueCatSupport {
    static var isLinked: Bool {
        #if canImport(RevenueCat)
        return true
        #else
        return false
        #endif
    }

    static func configure(_ config: AppConfig) {
        guard config.store.revenuecat, !config.store.revenuecatPublicKey.isEmpty, !LaunchArgs.isUITesting else { return }
        #if canImport(RevenueCat)
        Purchases.configure(with: Configuration.Builder(withAPIKey: config.store.revenuecatPublicKey)
            .with(purchasesAreCompletedBy: .myApp, storeKitVersion: .storeKit2)
            .build())
        #endif
    }
}
