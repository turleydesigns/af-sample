import Foundation

/// THE SWAP POINT. Features/Core is the placeholder feature every stamped app replaces with its own.
/// It shows the shape the rest of the template expects: a small model, local persistence, a free-tier
/// limit that opens the paywall, and analytics events. Keep the accessibility ids the UI tests use
/// (or update AppUITests/FlowTests.swift with your feature).
/// Never use an em dash (U+2014) in this file.

struct Item: Codable, Identifiable, Equatable {
    var id = UUID()
    var title: String
    var done = false
    var created = Date()
}

@MainActor
final class ItemStore: ObservableObject {
    @Published private(set) var items: [Item] = []
    private let url: URL

    init(fileName: String = "items.json") {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        url = dir.appendingPathComponent(fileName)
        if LaunchArgs.resetState { try? FileManager.default.removeItem(at: url) }
        load()
        if LaunchArgs.seedItems && items.isEmpty {
            items = ["Morning walk", "Call the bank", "Plan the weekend"].map { Item(title: $0) }
            items[0].done = true
            save()
        }
    }

    func add(_ title: String) {
        let t = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return }
        items.insert(Item(title: t), at: 0)
        save()
        Analytics.shared.track("item_added", ["count": String(items.count)])
    }

    func toggle(_ item: Item) {
        guard let i = items.firstIndex(where: { $0.id == item.id }) else { return }
        items[i].done.toggle()
        save()
    }

    func delete(at offsets: IndexSet) {
        for i in offsets.sorted(by: >) { items.remove(at: i) }
        save()
    }

    func deleteAll() {
        items = []
        save()
    }

    private func load() {
        guard let data = try? Data(contentsOf: url) else { return }
        items = (try? JSONDecoder().decode([Item].self, from: data)) ?? []
    }

    private func save() {
        guard let data = try? JSONEncoder().encode(items) else { return }
        try? data.write(to: url, options: .atomic)
    }
}
