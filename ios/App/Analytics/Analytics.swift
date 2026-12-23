import Foundation
import UIKit

/// First-party analytics: anonymous events batched to our own endpoint (app.json analytics.endpoint, the
/// factory hub). No third-party SDK, no IDFA, no tracking. The user can turn it off in Settings.
/// Payload: {"app": slug, "anon": random install id, "v": version, "events": [{"name", "ts", "props"}]}.
/// Never use an em dash (U+2014) in this file.

struct AnalyticsEvent: Codable, Equatable {
    let name: String
    let ts: Int
    let props: [String: String]
}

struct AnalyticsBatch: Codable, Equatable {
    let app: String
    let anon: String
    let v: String
    let events: [AnalyticsEvent]
}

/// Pure batching rules (tested): flush at `maxBatch` events, keep at most `maxQueue` (drop oldest).
struct EventQueue: Equatable {
    var events: [AnalyticsEvent] = []
    var maxBatch = 20
    var maxQueue = 500

    /// Returns true when the queue should be flushed now.
    mutating func append(_ e: AnalyticsEvent) -> Bool {
        events.append(e)
        if events.count > maxQueue { events.removeFirst(events.count - maxQueue) }
        return events.count >= maxBatch
    }

    mutating func drain() -> [AnalyticsEvent] {
        defer { events.removeAll() }
        return events
    }

    static func isValidName(_ name: String) -> Bool {
        !name.isEmpty && name.count <= 64 && name.allSatisfy { $0.isLetter || $0.isNumber || $0 == "_" || $0 == "." }
    }
}

@MainActor
final class Analytics {
    static let shared = Analytics()

    private var queue = EventQueue()
    private let config: AppConfig
    private let session: URLSession
    private static let optOutKey = "analytics.optOut"
    private static let anonKey = "analytics.anonId"

    init(config: AppConfig = .shared, session: URLSession = .shared) {
        self.config = config
        self.session = session
    }

    var optedOut: Bool {
        get { UserDefaults.standard.bool(forKey: Self.optOutKey) }
        set { UserDefaults.standard.set(newValue, forKey: Self.optOutKey) }
    }

    var enabled: Bool { config.analytics.enabled && !config.analytics.endpoint.isEmpty && !optedOut && !LaunchArgs.isUITesting }

    var anonID: String {
        if let id = UserDefaults.standard.string(forKey: Self.anonKey) { return id }
        let id = UUID().uuidString
        UserDefaults.standard.set(id, forKey: Self.anonKey)
        return id
    }

    func track(_ name: String, _ props: [String: String] = [:]) {
        guard enabled, EventQueue.isValidName(name) else { return }
        let e = AnalyticsEvent(name: name, ts: Int(Date().timeIntervalSince1970), props: props)
        if queue.append(e) { flush() }
    }

    func flush() {
        guard enabled, let url = URL(string: config.analytics.endpoint) else { return }
        let events = queue.drain()
        guard !events.isEmpty else { return }
        let batch = AnalyticsBatch(app: config.slug, anon: anonID, v: config.version, events: events)
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = try? JSONEncoder().encode(batch)
        req.timeoutInterval = 10
        session.dataTask(with: req).resume()   // fire and forget; a lost batch is acceptable
    }
}
