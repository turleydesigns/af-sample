import Foundation
import SwiftUI

/// The app's single source of truth, decoded from the bundled app.json (repo root, stamped by new-app).
/// Names, products, flags, onboarding and paywall copy all live there, so a new app is mostly its features.
/// Never use an em dash (U+2014) in this file.
struct AppConfig: Decodable, Equatable {
    struct Brand: Decodable, Equatable {
        let color: String
        let background: String
    }

    struct URLs: Decodable, Equatable {
        let site: String
        let privacy: String
        let terms: String
        let support: String
        let eula: String
    }

    struct Analytics: Decodable, Equatable {
        let enabled: Bool
        let endpoint: String
    }

    struct Product: Decodable, Equatable {
        let id: String
        let type: String          // "auto" (auto-renewable), "nonconsumable", "consumable", "nonrenewing"
        let period: String?       // ISO 8601, e.g. P1M, P1Y (auto only)
        let price: String         // reference price for the local StoreKit file and the offline fallback
        let name: String
        let description: String
    }

    struct Store: Decodable, Equatable {
        let groupName: String
        let revenuecat: Bool
        let revenuecatPublicKey: String
        let products: [Product]
    }

    struct Page: Decodable, Equatable, Identifiable {
        var id: String { title }
        let title: String
        let body: String
        let symbol: String
    }

    struct Paywall: Decodable, Equatable {
        let headline: String
        let subhead: String
        let bullets: [String]
    }

    let name: String
    let slug: String
    let bundleId: String
    let supportEmail: String
    let version: String
    let brand: Brand
    let hub: String
    let urls: URLs
    let analytics: Analytics
    let flags: [String: Bool]
    let freeLimit: Int
    let store: Store
    let onboarding: [Page]
    let paywall: Paywall

    static let shared: AppConfig = {
        do { return try load(bundle: .main) } catch {
            // A missing or broken app.json is a build mistake; fail loudly in debug, stay usable in release.
            assertionFailure("app.json could not be loaded: \(error)")
            return .fallback
        }
    }()

    static func load(bundle: Bundle) throws -> AppConfig {
        guard let url = bundle.url(forResource: "app", withExtension: "json") else {
            throw CocoaError(.fileNoSuchFile)
        }
        return try decode(Data(contentsOf: url))
    }

    static func decode(_ data: Data) throws -> AppConfig {
        try JSONDecoder().decode(AppConfig.self, from: data)
    }

    var productIDs: [String] { store.products.map(\.id) }

    func product(_ id: String) -> Product? { store.products.first { $0.id == id } }

    static let fallback = AppConfig(
        name: "App", slug: "app", bundleId: "com.example.app", supportEmail: "support@example.com", version: "0.0.0",
        brand: Brand(color: "#3B5BFD", background: "#0E1430"), hub: "",
        urls: URLs(site: "", privacy: "", terms: "", support: "", eula: "https://www.apple.com/legal/internet-services/itunes/dev/stdeula/"),
        analytics: Analytics(enabled: false, endpoint: ""), flags: [:], freeLimit: 3,
        store: Store(groupName: "Pro", revenuecat: false, revenuecatPublicKey: "", products: []),
        onboarding: [], paywall: Paywall(headline: "Go Pro", subhead: "", bullets: []))
}

extension Color {
    /// "#RRGGBB" or "RRGGBB". Anything else gives gray, never a crash.
    init(hex: String) {
        let rgb = HexColor.parse(hex) ?? (0.5, 0.5, 0.5)
        self.init(red: rgb.0, green: rgb.1, blue: rgb.2)
    }
}

enum HexColor {
    static func parse(_ hex: String) -> (Double, Double, Double)? {
        var s = hex.trimmingCharacters(in: .whitespaces)
        if s.hasPrefix("#") { s.removeFirst() }
        guard s.count == 6, let v = UInt32(s, radix: 16) else { return nil }
        return (Double((v >> 16) & 0xFF) / 255, Double((v >> 8) & 0xFF) / 255, Double(v & 0xFF) / 255)
    }
}

/// Launch arguments the UI tests and screenshot runs use. Never shipped behavior, only test switches.
enum LaunchArgs {
    static var args: [String] { ProcessInfo.processInfo.arguments }
    static var isUITesting: Bool { args.contains("-uiTesting") }
    static var resetState: Bool { args.contains("-resetState") }
    static var skipOnboarding: Bool { args.contains("-skipOnboarding") }
    static var showPaywall: Bool { args.contains("-showPaywall") }
    static var seedItems: Bool { args.contains("-seedItems") }
    /// App Store screenshot runs: hide transient states (like "store not reachable") that must never be in a listing.
    static var screenshots: Bool { args.contains("-screenshots") }
}
