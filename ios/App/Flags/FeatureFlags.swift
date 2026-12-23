import Foundation

/// Feature flags. Order of precedence (highest first):
///   1. a launch argument `-flag.<name> YES|NO` (UI tests, local debugging),
///   2. the remote value from the hub (GET <hub>/flags/<slug>, cached, refreshed on launch),
///   3. the default in app.json "flags".
/// Usage: `flags.isOn("showStreak")`. Add a flag by adding it to app.json; flip it remotely in the hub's
/// flags file without shipping a build.
/// Never use an em dash (U+2014) in this file.

enum FlagResolver {
    static func resolve(_ name: String, defaults: [String: Bool], remote: [String: Bool], launch: [String: Bool]) -> Bool {
        if let v = launch[name] { return v }
        if let v = remote[name] { return v }
        return defaults[name] ?? false
    }

    /// Parses `-flag.<name> YES|NO|1|0|true|false` pairs out of process arguments.
    static func launchOverrides(_ args: [String]) -> [String: Bool] {
        var out: [String: Bool] = [:]
        var i = 0
        while i < args.count {
            let a = args[i]
            if a.hasPrefix("-flag."), i + 1 < args.count {
                let name = String(a.dropFirst("-flag.".count))
                switch args[i + 1].lowercased() {
                case "yes", "1", "true": out[name] = true
                case "no", "0", "false": out[name] = false
                default: break
                }
                i += 2
                continue
            }
            i += 1
        }
        return out
    }
}

@MainActor
final class FeatureFlags: ObservableObject {
    @Published private(set) var remote: [String: Bool]
    private let config: AppConfig
    private let launch: [String: Bool]
    private static let cacheKey = "flags.remote"

    init(config: AppConfig = .shared, args: [String] = ProcessInfo.processInfo.arguments) {
        self.config = config
        self.launch = FlagResolver.launchOverrides(args)
        self.remote = (UserDefaults.standard.dictionary(forKey: Self.cacheKey) as? [String: Bool]) ?? [:]
    }

    func isOn(_ name: String) -> Bool {
        FlagResolver.resolve(name, defaults: config.flags, remote: remote, launch: launch)
    }

    func refresh() async {
        guard !LaunchArgs.isUITesting, !config.hub.isEmpty,
              let url = URL(string: "\(config.hub)/flags/\(config.slug)") else { return }
        do {
            let (data, resp) = try await URLSession.shared.data(from: url)
            guard (resp as? HTTPURLResponse)?.statusCode == 200,
                  let decoded = try? JSONDecoder().decode([String: Bool].self, from: data) else { return }
            remote = decoded
            UserDefaults.standard.set(decoded, forKey: Self.cacheKey)
        } catch {
            // offline: keep the cached values
        }
    }
}
