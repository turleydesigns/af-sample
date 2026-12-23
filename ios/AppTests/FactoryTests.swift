import XCTest
@testable import AFSample

/// Unit tests for the factory plumbing every stamped app shares. CI-safe: no network, no StoreKit daemon.
/// Add the app's own feature tests in new files next to this one.
/// Never use an em dash (U+2014) in this file.
final class ConfigTests: XCTestCase {
    func testBundledConfigLoadsAndNamesTheApp() throws {
        let c = try AppConfig.load(bundle: .main)
        XCTAssertFalse(c.name.isEmpty)
        XCTAssertFalse(c.name.contains("__"), "app.json still has a template token: \(c.name)")
        XCTAssertEqual(c.bundleId, Bundle.main.bundleIdentifier)
        XCTAssertFalse(c.store.products.isEmpty)
        XCTAssertFalse(c.onboarding.isEmpty)
    }

    func testEveryProductIdStartsWithTheBundleId() throws {
        let c = try AppConfig.load(bundle: .main)
        for p in c.store.products {
            XCTAssertTrue(p.id.hasPrefix(c.bundleId + "."), "\(p.id) should start with \(c.bundleId).")
        }
    }

    func testLegalAndSupportURLsAreHTTPS() throws {
        let c = try AppConfig.load(bundle: .main)
        for s in [c.urls.privacy, c.urls.terms, c.urls.support, c.urls.eula] {
            XCTAssertTrue(s.hasPrefix("https://"), s)
            XCTAssertNotNil(URL(string: s))
        }
    }

    func testHexColorParsing() {
        let rgb = HexColor.parse("#FF8000")
        XCTAssertEqual(rgb?.0, 1.0)
        XCTAssertEqual(rgb?.2, 0.0)
        XCTAssertNil(HexColor.parse("nope"))
    }
}

final class StoreLogicTests: XCTestCase {
    let ids = ["a.pro.monthly", "a.pro.lifetime", "a.coins"]
    let now = Date(timeIntervalSince1970: 1_800_000_000)

    func testActiveSubscription() {
        XCTAssertTrue(EntitlementRule.isActive(productID: "a.pro.monthly", knownIDs: ids, productType: "auto",
                                               expirationDate: now.addingTimeInterval(60), revocationDate: nil, now: now))
    }

    func testExpiredSubscription() {
        XCTAssertFalse(EntitlementRule.isActive(productID: "a.pro.monthly", knownIDs: ids, productType: "auto",
                                                expirationDate: now.addingTimeInterval(-60), revocationDate: nil, now: now))
    }

    func testRevokedNeverActive() {
        XCTAssertFalse(EntitlementRule.isActive(productID: "a.pro.lifetime", knownIDs: ids, productType: "nonconsumable",
                                                expirationDate: nil, revocationDate: now, now: now))
    }

    func testLifetimeActiveWithoutExpiry() {
        XCTAssertTrue(EntitlementRule.isActive(productID: "a.pro.lifetime", knownIDs: ids, productType: "nonconsumable",
                                               expirationDate: nil, revocationDate: nil, now: now))
    }

    func testUnknownAndConsumableDoNotUnlock() {
        XCTAssertFalse(EntitlementRule.isActive(productID: "other", knownIDs: ids, productType: "auto",
                                                expirationDate: now.addingTimeInterval(60), revocationDate: nil, now: now))
        XCTAssertFalse(EntitlementRule.isActive(productID: "a.coins", knownIDs: ids, productType: "consumable",
                                                expirationDate: nil, revocationDate: nil, now: now))
    }

    func testFreeTierLimit() {
        XCTAssertTrue(FreeTier.canAdd(currentCount: 2, isPro: false, limit: 3))
        XCTAssertFalse(FreeTier.canAdd(currentCount: 3, isPro: false, limit: 3))
        XCTAssertTrue(FreeTier.canAdd(currentCount: 300, isPro: true, limit: 3))
    }

    func testFallbackPriceLabel() {
        let p = AppConfig.Product(id: "x", type: "auto", period: "P1M", price: "4.99", name: "M", description: "")
        XCTAssertEqual(EntitlementRule.fallbackPriceLabel(p), "$4.99 / month")
    }
}

/// The local StoreKit file must list exactly the products app.json names (tools/gen-storekit.py keeps them in sync).
final class StoreKitFileTests: XCTestCase {
    func testStoreKitFileMatchesAppJSON() throws {
        let url = try XCTUnwrap(Bundle(for: Self.self).url(forResource: "Products", withExtension: "storekit"))
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any])
        var ids: [String] = []
        for p in (json["products"] as? [[String: Any]]) ?? [] { if let id = p["productID"] as? String { ids.append(id) } }
        for p in (json["nonRenewingSubscriptions"] as? [[String: Any]]) ?? [] { if let id = p["productID"] as? String { ids.append(id) } }
        for g in (json["subscriptionGroups"] as? [[String: Any]]) ?? [] {
            for s in (g["subscriptions"] as? [[String: Any]]) ?? [] { if let id = s["productID"] as? String { ids.append(id) } }
        }
        let config = try AppConfig.load(bundle: .main)
        XCTAssertEqual(Set(ids), Set(config.productIDs))
    }
}

final class AnalyticsTests: XCTestCase {
    func testQueueFlushesAtBatchSizeAndCapsLength() {
        var q = EventQueue(maxBatch: 3, maxQueue: 4)
        let e = AnalyticsEvent(name: "x", ts: 1, props: [:])
        XCTAssertFalse(q.append(e))
        XCTAssertFalse(q.append(e))
        XCTAssertTrue(q.append(e))
        _ = q.append(e); _ = q.append(e)
        XCTAssertEqual(q.events.count, 4)
        XCTAssertEqual(q.drain().count, 4)
        XCTAssertTrue(q.events.isEmpty)
    }

    func testEventNames() {
        XCTAssertTrue(EventQueue.isValidName("paywall_viewed"))
        XCTAssertFalse(EventQueue.isValidName(""))
        XCTAssertFalse(EventQueue.isValidName("has space"))
    }

    func testBatchEncodesTheHubShape() throws {
        let b = AnalyticsBatch(app: "s", anon: "id", v: "1.0", events: [AnalyticsEvent(name: "app_open", ts: 5, props: ["k": "v"])])
        let obj = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(b)) as? [String: Any])
        XCTAssertEqual(obj["app"] as? String, "s")
        XCTAssertEqual((obj["events"] as? [[String: Any]])?.first?["name"] as? String, "app_open")
    }
}

final class FlagTests: XCTestCase {
    func testPrecedenceLaunchThenRemoteThenDefault() {
        XCTAssertTrue(FlagResolver.resolve("a", defaults: ["a": false], remote: [:], launch: ["a": true]))
        XCTAssertFalse(FlagResolver.resolve("a", defaults: ["a": true], remote: ["a": false], launch: [:]))
        XCTAssertTrue(FlagResolver.resolve("a", defaults: ["a": true], remote: [:], launch: [:]))
        XCTAssertFalse(FlagResolver.resolve("missing", defaults: [:], remote: [:], launch: [:]))
    }

    func testLaunchArgumentParsing() {
        let o = FlagResolver.launchOverrides(["app", "-flag.showStreak", "YES", "-flag.x", "0", "-other", "1"])
        XCTAssertEqual(o, ["showStreak": true, "x": false])
    }
}
