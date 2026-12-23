import SwiftUI
import StoreKit

/// Paywall over StoreKit 2. Products and copy come from app.json; prices come from the App Store (or the
/// local StoreKit file in the simulator). Shows the Terms of Use (EULA) and Privacy links and Restore, which
/// App Review requires on any subscription screen (guideline 3.1.2).
/// Never use an em dash (U+2014) in this file.
struct PaywallView: View {
    @EnvironmentObject private var store: StoreService
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @State private var selected: String?
    private let config = AppConfig.shared

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    Image(systemName: "star.circle.fill")
                        .font(.system(size: 56))
                        .foregroundStyle(Color(hex: config.brand.color))
                        .frame(maxWidth: .infinity)
                    Text(config.paywall.headline)
                        .font(.largeTitle.bold())
                        .frame(maxWidth: .infinity)
                        .accessibilityIdentifier("paywall.headline")
                    Text(config.paywall.subhead)
                        .font(.title3)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: .infinity)
                    VStack(alignment: .leading, spacing: 10) {
                        ForEach(config.paywall.bullets, id: \.self) { b in
                            Label(b, systemImage: "checkmark.circle.fill")
                        }
                    }
                    .padding(.vertical, 4)

                    VStack(spacing: 12) {
                        ForEach(config.store.products, id: \.id) { p in
                            planRow(p)
                        }
                    }

                    if store.isPro {
                        Label("Pro is active. Thank you!", systemImage: "checkmark.seal.fill")
                            .foregroundStyle(.green)
                            .accessibilityIdentifier("paywall.active")
                    }

                    Button {
                        Task { await buy() }
                    } label: {
                        Text(store.busy ? "Working..." : "Continue")
                            .font(.headline)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 16)
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(store.busy || selectedProduct == nil || store.isPro)
                    .accessibilityIdentifier("paywall.buy")

                    if let err = store.lastError {
                        Text(err).font(.footnote).foregroundStyle(.red).accessibilityIdentifier("paywall.error")
                    }
                    if store.loadFailed && !LaunchArgs.screenshots {
                        Text("The App Store is not reachable right now. Prices shown are for reference.")
                            .font(.footnote).foregroundStyle(.secondary)
                    }

                    HStack(spacing: 16) {
                        Button("Restore") { Task { await store.restore() } }
                            .accessibilityIdentifier("paywall.restore")
                        Button("Terms of Use") { open(config.urls.eula) }
                        Button("Privacy") { open(config.urls.privacy) }
                    }
                    .font(.footnote)
                    .frame(maxWidth: .infinity)

                    Text("Subscriptions renew automatically unless cancelled at least 24 hours before the end of the current period. Manage or cancel any time in your Apple Account settings.")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
                .padding(24)
            }
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button { dismiss() } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary) }
                        .accessibilityIdentifier("paywall.close")
                        .accessibilityLabel("Close")
                }
            }
            .onAppear {
                if selected == nil { selected = config.store.products.first?.id }
                Analytics.shared.track("paywall_viewed")
            }
        }
    }

    private var selectedProduct: Product? { selected.flatMap { store.product($0) } }

    @ViewBuilder
    private func planRow(_ p: AppConfig.Product) -> some View {
        let live = store.product(p.id)
        let isSelected = selected == p.id
        Button { selected = p.id } label: {
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text(live?.displayName ?? p.name).font(.headline)
                    Text(live?.description ?? p.description).font(.footnote).foregroundStyle(.secondary)
                }
                Spacer()
                Text(live.map { priceLabel($0, period: p.period) } ?? EntitlementRule.fallbackPriceLabel(p))
                    .font(.headline)
            }
            .padding(16)
            .background(RoundedRectangle(cornerRadius: 14).strokeBorder(isSelected ? Color.accentColor : Color.secondary.opacity(0.3), lineWidth: isSelected ? 2 : 1))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("paywall.plan.\(p.id)")
    }

    private func priceLabel(_ product: Product, period: String?) -> String {
        switch period {
        case "P1M": return "\(product.displayPrice) / month"
        case "P1Y": return "\(product.displayPrice) / year"
        case "P1W": return "\(product.displayPrice) / week"
        default: return product.displayPrice
        }
    }

    private func buy() async {
        guard let p = selectedProduct else { return }
        if await store.purchase(p) { dismiss() }
    }

    private func open(_ s: String) {
        if let u = URL(string: s) { openURL(u) }
    }
}
