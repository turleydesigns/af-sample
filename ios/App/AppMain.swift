import SwiftUI

/// App entry. Wires the shared services (store, flags, analytics) once and hands them to the views.
/// Never use an em dash (U+2014) in this file.
@main
struct FactoryApp: App {
    @StateObject private var store = StoreService()
    @StateObject private var flags = FeatureFlags()
    @StateObject private var items = ItemStore()
    @Environment(\.scenePhase) private var phase

    init() {
        if LaunchArgs.resetState {
            for key in ["onboarded", "analytics.optOut", "flags.remote"] { UserDefaults.standard.removeObject(forKey: key) }
        }
        if LaunchArgs.skipOnboarding { UserDefaults.standard.set(true, forKey: "onboarded") }
        RevenueCatSupport.configure(AppConfig.shared)
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(store)
                .environmentObject(flags)
                .environmentObject(items)
                .tint(Color(hex: AppConfig.shared.brand.color))
                .task {
                    Analytics.shared.track("app_open")
                    await store.loadProducts()
                    await flags.refresh()
                }
        }
        .onChange(of: phase) { _, newPhase in
            if newPhase == .background { Analytics.shared.flush() }
        }
    }
}

struct RootView: View {
    @AppStorage("onboarded") private var onboarded = false
    @EnvironmentObject private var flags: FeatureFlags
    @EnvironmentObject private var store: StoreService
    @State private var paywallAfterOnboarding = false

    var body: some View {
        Group {
            if onboarded {
                CoreFeatureView()
            } else {
                OnboardingView {
                    onboarded = true
                    Analytics.shared.track("onboarding_completed")
                    if flags.isOn("paywallAfterOnboarding") && !store.isPro && !LaunchArgs.isUITesting {
                        paywallAfterOnboarding = true
                    }
                }
            }
        }
        .sheet(isPresented: $paywallAfterOnboarding) { PaywallView() }
        .onAppear { if LaunchArgs.showPaywall { paywallAfterOnboarding = true } }
    }
}
