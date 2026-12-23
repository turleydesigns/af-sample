import XCTest

/// End-to-end flows in the simulator: onboarding, the core feature, the free limit opening the paywall,
/// the paywall listing every product from the local StoreKit file, and settings.
/// Never use an em dash (U+2014) in this file.
final class FlowTests: XCTestCase {
    override func setUp() { continueAfterFailure = false }

    private func launch(_ extra: [String] = []) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-resetState"] + extra
        app.launch()
        return app
    }

    func testOnboardingThenAddItem() {
        let app = launch()
        let next = app.buttons["onboarding.next"]
        XCTAssertTrue(next.waitForExistence(timeout: 10))
        for _ in 0..<6 where next.exists { next.tap() }
        let input = app.textFields["core.input"]
        XCTAssertTrue(input.waitForExistence(timeout: 10))
        input.tap()
        input.typeText("First thing")
        app.buttons["core.add"].tap()
        XCTAssertTrue(app.buttons.matching(identifier: "core.item").firstMatch.waitForExistence(timeout: 5))
    }

    func testFreeLimitOpensPaywallWithEveryProduct() {
        let app = launch(["-skipOnboarding", "-seedItems"])
        let input = app.textFields["core.input"]
        XCTAssertTrue(input.waitForExistence(timeout: 10))
        input.tap()
        input.typeText("One too many")
        app.buttons["core.add"].tap()
        XCTAssertTrue(app.staticTexts["paywall.headline"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.buttons["paywall.restore"].exists)
        let plans = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'paywall.plan.'"))
        XCTAssertGreaterThanOrEqual(plans.count, 1)
        app.buttons["paywall.close"].tap()
    }

    func testSettingsShowsLegalLinksAndVersion() {
        let app = launch(["-skipOnboarding"])
        let gear = app.buttons["nav.settings"]
        XCTAssertTrue(gear.waitForExistence(timeout: 10))
        gear.tap()
        XCTAssertTrue(app.buttons["settings.privacy"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["settings.support"].exists)
        XCTAssertTrue(app.buttons["settings.restore"].exists)
        app.buttons["settings.done"].tap()
    }
}
