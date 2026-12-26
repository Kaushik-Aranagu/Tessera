import XCTest

/// The two older Homes are gone. A phone that still has one of them stored opens on Bridge, never on a blank screen.
/// The stored list is passed as a launch argument, so nothing is left on the simulator.
@MainActor
final class OldHomeSettingUITests: SimulatorOnlyTestCase {
    private func assertBridgeOpens(stored: String, file: StaticString = #filePath, line: UInt = #line) {
        let app = XCUIApplication()
        app.launchArguments = ["-review.sampleData", "On", "-demoTime", "18:10", "-featureFlags.off", stored]
        app.launch()
        let ask = XCUIApplication(bundleIdentifier: "com.apple.springboard").buttons["Don’t Allow"]
        if ask.waitForExistence(timeout: 4) {
            ask.tap()
        }
        let settings = app.buttons.matching(NSPredicate(format: "label ==[c] %@", "Settings")).firstMatch
        XCTAssertTrue(settings.waitForExistence(timeout: 30), "Bridge is open with \(stored)", file: file, line: line)
        settings.tap()
        XCTAssertTrue(
            app.staticTexts["Settings"].waitForExistence(timeout: 10),
            "Settings opens",
            file: file,
            line: line
        )
        XCTAssertFalse(app.staticTexts["Home is"].exists, "The choice is gone", file: file, line: line)
    }

    func testAPhoneThatChoseHomeV2OpensOnBridge() {
        assertBridgeOpens(stored: "homeMosaic;homeMosaicMoments;homeMosaicMoods")
    }

    func testAPhoneWithBothHomeSwitchesOffOpensOnBridge() {
        assertBridgeOpens(stored: "homeMosaic;homeV2")
    }
}
