import XCTest

/// QA L2: a workout opened and never logged is wrapped up after 6 hours, and the line beside the soul offers UNDO.
@MainActor
final class WrapUpUndoUITests: SimulatorOnlyTestCase {
    func testEmptyWrapUpLineHasUndo() {
        let app = XCUIApplication()
        app.launchArguments = ["-demo", "-demoTime", "10:00", "-resetDemo", "-shellTess", "enter:deck"]
        app.launch()
        let start = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Start, ")).firstMatch
        XCTAssertTrue(start.waitForExistence(timeout: 25))
        sleep(2)
        // A start is held.
        start.press(forDuration: 0.9)
        sleep(3)
        app.terminate()

        // Eight hours on, nothing logged: Core wraps it up on launch and says so beside the soul.
        app.launchArguments = ["-demo", "-demoTime", "18:10"]
        app.launch()
        let line = app.staticTexts.matching(NSPredicate(format: "label ENDSWITH %@", "no sets, not saved")).firstMatch
        XCTAssertTrue(line.waitForExistence(timeout: 15))
        let undo = app.buttons.matching(NSPredicate(format: "label ==[c] %@", "Undo")).firstMatch
        XCTAssertTrue(undo.waitForExistence(timeout: 2))
        sleep(2)
        undo.tap()
        sleep(3)
    }

    /// A change made on Home, and one made in a room just before coming back, both say so beside Tess with Undo.
    func testAChangeOnHomeOrJustBeforeItHasUndo() {
        for scene in ["homedone", "backundo"] {
            let app = XCUIApplication()
            app.launchArguments = ["-demo", "-demoTime", "18:10", "-resetDemo", "-talkWalk", scene]
            app.launch()
            let undo = app.buttons.matching(identifier: "Undo").firstMatch
            XCTAssertTrue(undo.waitForExistence(timeout: 40), "\(scene): no Undo\n\(app.debugDescription)")
            if scene == "backundo" {
                // Long enough to be back on Home, and well inside its 10 s.
                sleep(4)
                XCTAssertTrue(undo.exists, "the Undo came to Home with him")
            }
            undo.tap()
            let said = app.staticTexts.matching(NSPredicate(format: "label ENDSWITH[c] %@", "taken back")).firstMatch
            XCTAssertTrue(said.waitForExistence(timeout: 3), "\(scene): Undo says what it took back")
            app.terminate()
        }
    }
}
