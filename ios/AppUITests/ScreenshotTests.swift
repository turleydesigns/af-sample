import XCTest

/// App Store screenshots. Each test leaves one PNG named after the test in $SHOTS_DIR (set it with
/// TEST_RUNNER_SHOTS_DIR=... on the xcodebuild command line) and attaches it to the result bundle, so CI can
/// pull it out with xcresulttool. Run on an iPhone 17 Pro Max / 16 Pro Max simulator for the 6.9-inch set
/// (1320 x 2868). tools/aso.py frames them with the captions from app.json "aso.screenshots".
/// Never use an em dash (U+2014) in this file.
final class ScreenshotTests: XCTestCase {
    override func setUp() { continueAfterFailure = false }

    private func launch(_ extra: [String]) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-resetState", "-screenshots"] + extra
        app.launch()
        return app
    }

    private func shoot(_ name: String) {
        let shot = XCUIScreen.main.screenshot()
        let a = XCTAttachment(screenshot: shot)
        a.name = name
        a.lifetime = .keepAlways
        add(a)
        if let dir = ProcessInfo.processInfo.environment["SHOTS_DIR"], !dir.isEmpty {
            try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
            try? shot.pngRepresentation.write(to: URL(fileURLWithPath: dir).appendingPathComponent("\(name).png"))
        }
    }

    func testShot01Home() {
        let app = launch(["-skipOnboarding", "-seedItems"])
        XCTAssertTrue(app.buttons.matching(identifier: "core.item").firstMatch.waitForExistence(timeout: 10))
        shoot("testShot01Home")
    }

    func testShot02Onboarding() {
        let app = launch([])
        XCTAssertTrue(app.buttons["onboarding.next"].waitForExistence(timeout: 10))
        shoot("testShot02Onboarding")
    }

    func testShot03Paywall() {
        let app = launch(["-skipOnboarding", "-showPaywall"])
        XCTAssertTrue(app.staticTexts["paywall.headline"].waitForExistence(timeout: 10))
        sleep(2) // let StoreKit prices arrive so the shot shows real prices, not the fallback
        shoot("testShot03Paywall")
    }

    func testShot04Settings() {
        let app = launch(["-skipOnboarding"])
        let gear = app.buttons["nav.settings"]
        XCTAssertTrue(gear.waitForExistence(timeout: 10))
        gear.tap()
        XCTAssertTrue(app.buttons["settings.privacy"].waitForExistence(timeout: 5))
        shoot("testShot04Settings")
    }
}
