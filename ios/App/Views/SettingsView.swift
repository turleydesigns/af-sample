import SwiftUI
import StoreKit

/// Settings: Pro status, restore, manage subscription, analytics opt-out, support and legal links, version.
/// Never use an em dash (U+2014) in this file.
struct SettingsView: View {
    @EnvironmentObject private var store: StoreService
    @EnvironmentObject private var items: ItemStore
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @State private var showPaywall = false
    @State private var analyticsOn = !Analytics.shared.optedOut
    @State private var confirmErase = false
    @AppStorage("onboarded") private var onboarded = true
    private let config = AppConfig.shared

    var body: some View {
        NavigationStack {
            Form {
                Section("Pro") {
                    if store.isPro {
                        Label("Pro is active", systemImage: "checkmark.seal.fill")
                            .accessibilityIdentifier("settings.proActive")
                        Button("Manage subscription") {
                            Task {
                                if let scene = UIApplication.shared.connectedScenes.first as? UIWindowScene {
                                    try? await AppStore.showManageSubscriptions(in: scene)
                                }
                            }
                        }
                    } else {
                        Button("Go Pro") { showPaywall = true }
                            .accessibilityIdentifier("settings.goPro")
                    }
                    Button("Restore Purchases") { Task { await store.restore() } }
                        .accessibilityIdentifier("settings.restore")
                    if let err = store.lastError { Text(err).font(.footnote).foregroundStyle(.secondary) }
                }

                Section {
                    Toggle("Share anonymous usage", isOn: $analyticsOn)
                        .accessibilityIdentifier("settings.analytics")
                        .onChange(of: analyticsOn) { _, on in Analytics.shared.optedOut = !on }
                    Button("Erase all items", role: .destructive) { confirmErase = true }
                } header: {
                    Text("Privacy")
                } footer: {
                    Text("Your items stay on this iPhone. Usage counts are anonymous and never sold.")
                }

                Section("Help") {
                    Button("Support") { open(config.urls.support) }
                        .accessibilityIdentifier("settings.support")
                    Button("Email us") { open("mailto:\(config.supportEmail)") }
                    Button("Privacy Policy") { open(config.urls.privacy) }
                        .accessibilityIdentifier("settings.privacy")
                    Button("Terms of Use") { open(config.urls.terms) }
                    Button("Show onboarding again") { onboarded = false; dismiss() }
                }

                Section {
                    LabeledContent("Version", value: versionString)
                        .accessibilityIdentifier("settings.version")
                }
            }
            .navigationTitle("Settings")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { dismiss() }.accessibilityIdentifier("settings.done")
                }
            }
            .sheet(isPresented: $showPaywall) { PaywallView() }
            .confirmationDialog("Erase all items?", isPresented: $confirmErase, titleVisibility: .visible) {
                Button("Erase", role: .destructive) { items.deleteAll() }
            }
        }
    }

    private var versionString: String {
        let v = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "?"
        let b = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "?"
        return "\(v) (\(b))"
    }

    private func open(_ s: String) {
        if let u = URL(string: s) { openURL(u) }
    }
}
