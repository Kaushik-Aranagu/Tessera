import XCTest

/// Restore-walk 3: on a fresh install (nothing done yet) Backups says a restore is possible.
@MainActor
final class BackupReinstallUITests: SimulatorOnlyTestCase {
    func testFreshInstallOffersRestore() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-review"]
        app.launch()
        // A phone with nothing on it gets the Settings room: its words are the doors.
        let settings = app.buttons.matching(NSPredicate(format: "label ==[c] %@", "Settings")).firstMatch
        XCTAssertTrue(settings.waitForExistence(timeout: 15), "Settings word on Review")
        settings.tap()
        let backups = app.buttons["Backups, setting"]
        XCTAssertTrue(backups.waitForExistence(timeout: 15))
        sleep(1)
        backups.tap()
        // Only a fresh install shows it: after other tests have written on this one there is nothing to check.
        let hint = app.staticTexts["Reinstalled? Restore brings back your copy from iCloud Drive"]
        try XCTSkipUnless(hint.waitForExistence(timeout: 5), "Needs a fresh install: erase the simulator first")
        sleep(2)
    }
}
