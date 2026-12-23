import SwiftUI

/// Onboarding pages from app.json "onboarding". Swipe or tap Continue; the last page finishes.
/// Never use an em dash (U+2014) in this file.
struct OnboardingView: View {
    let onFinish: () -> Void
    @State private var page = 0
    private let config = AppConfig.shared

    var body: some View {
        let pages = config.onboarding
        VStack(spacing: 24) {
            TabView(selection: $page) {
                ForEach(Array(pages.enumerated()), id: \.offset) { index, p in
                    VStack(spacing: 20) {
                        Spacer()
                        Image(systemName: p.symbol)
                            .font(.system(size: 72, weight: .semibold))
                            .foregroundStyle(Color(hex: config.brand.color))
                            .accessibilityHidden(true)
                        Text(p.title)
                            .font(.largeTitle.bold())
                            .multilineTextAlignment(.center)
                        Text(p.body)
                            .font(.title3)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                        Spacer()
                    }
                    .padding(.horizontal, 32)
                    .tag(index)
                }
            }
            .tabViewStyle(.page(indexDisplayMode: .always))
            .indexViewStyle(.page(backgroundDisplayMode: .always))

            Button {
                if page < pages.count - 1 {
                    withAnimation { page += 1 }
                } else {
                    onFinish()
                }
            } label: {
                Text(page < pages.count - 1 ? "Continue" : "Get started")
                    .font(.headline)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 16)
            }
            .buttonStyle(.borderedProminent)
            .padding(.horizontal, 24)
            .accessibilityIdentifier("onboarding.next")

            Button("Skip", action: onFinish)
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .accessibilityIdentifier("onboarding.skip")
                .padding(.bottom, 12)
        }
        .onAppear { if pages.isEmpty { onFinish() } }
    }
}
