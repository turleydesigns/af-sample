import SwiftUI

/// THE SWAP POINT (see ItemStore.swift). Replace this view with the app's real home screen.
/// Never use an em dash (U+2014) in this file.
struct CoreFeatureView: View {
    @EnvironmentObject private var store: StoreService
    @EnvironmentObject private var flags: FeatureFlags
    @EnvironmentObject private var items: ItemStore
    @State private var draft = ""
    @State private var showPaywall = false
    @State private var showSettings = false
    private let config = AppConfig.shared

    var body: some View {
        NavigationStack {
            List {
                Section {
                    HStack {
                        TextField("Add an item", text: $draft)
                            .accessibilityIdentifier("core.input")
                            .onSubmit(add)
                        Button(action: add) {
                            Image(systemName: "plus.circle.fill").font(.title2)
                        }
                        .accessibilityIdentifier("core.add")
                        .disabled(draft.trimmingCharacters(in: .whitespaces).isEmpty)
                    }
                    if !store.isPro {
                        Text("\(items.items.count) of \(config.freeLimit) free items used")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                            .accessibilityIdentifier("core.freeCount")
                    }
                }
                if flags.isOn("showStreak") {
                    Section { Label("\(items.items.filter(\.done).count) done", systemImage: "flame") }
                }
                Section {
                    if items.items.isEmpty {
                        Text("Nothing here yet. Add your first item above.")
                            .foregroundStyle(.secondary)
                            .accessibilityIdentifier("core.empty")
                    }
                    ForEach(items.items) { item in
                        Button { items.toggle(item) } label: {
                            HStack {
                                Image(systemName: item.done ? "checkmark.circle.fill" : "circle")
                                    .foregroundStyle(item.done ? Color.accentColor : .secondary)
                                Text(item.title)
                                    .strikethrough(item.done)
                                    .foregroundStyle(.primary)
                            }
                        }
                        .accessibilityIdentifier("core.item")
                    }
                    .onDelete { items.delete(at: $0) }
                }
            }
            .navigationTitle(config.name)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button { showSettings = true } label: { Image(systemName: "gearshape") }
                        .accessibilityIdentifier("nav.settings")
                        .accessibilityLabel("Settings")
                }
                if !store.isPro {
                    ToolbarItem(placement: .topBarLeading) {
                        Button("Go Pro") { showPaywall = true }
                            .accessibilityIdentifier("nav.pro")
                    }
                }
            }
            .sheet(isPresented: $showPaywall) { PaywallView() }
            .sheet(isPresented: $showSettings) { SettingsView() }
        }
    }

    private func add() {
        guard FreeTier.canAdd(currentCount: items.items.count, isPro: store.isPro, limit: config.freeLimit) else {
            Analytics.shared.track("paywall_shown", ["from": "limit"])
            showPaywall = true
            return
        }
        items.add(draft)
        draft = ""
    }
}
