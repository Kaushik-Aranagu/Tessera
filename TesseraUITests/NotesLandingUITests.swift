import XCTest

/// Landing contract §5-§6 on the Notes landing: the word wall's words open their note, the dial turns and opens its
/// door, the action word asks for a note, and the left edge goes back. Simulator only.
@MainActor
final class NotesLandingUITests: SimulatorOnlyTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    /// The foot action reads "Write, A note" (verb, then object) to VoiceOver, so match it by its first word.
    private func writeWord(_ app: XCUIApplication) -> XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH 'Write'")).firstMatch
    }

    private func launch() -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-notes", "-demoNotes", "-review.landingPages", "On", "-demoTime", "18:10"]
        app.launch()
        return app
    }

    func testTheLandingShowsTitleWallDialAndAction() {
        let app = launch()
        XCTAssertTrue(app.staticTexts["Log"].waitForExistence(timeout: 30), "The room title is on the landing")
        XCTAssertTrue(app.buttons["Opens it"].firstMatch.exists || writeWord(app).exists)
        XCTAssertTrue(writeWord(app).exists, "The action word sits at the foot")
        XCTAssertTrue(app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'All notes'")).firstMatch.exists,
                      "The doors dial shows All notes")
    }

    func testTappingAWallWordOpensItsNote() {
        let app = launch()
        XCTAssertTrue(app.staticTexts["Log"].waitForExistence(timeout: 30))
        let word = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Sleep' OR label BEGINSWITH 'Ideas'")).firstMatch
        XCTAssertTrue(word.waitForExistence(timeout: 10), "A note word is on the wall")
        word.tap()
        XCTAssertFalse(writeWord(app).waitForExistence(timeout: 3), "The landing was left for the note")
    }

    func testTheActionWordAsksForANote() {
        let app = launch()
        let action = writeWord(app)
        XCTAssertTrue(action.waitForExistence(timeout: 30))
        action.tap()
        XCTAssertTrue(app.alerts["New note"].waitForExistence(timeout: 5), "A tap on the action word asks for a note")
    }

    func testTappingTheFocusedDoorOpensIt() {
        let app = launch()
        let door = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'All notes'")).firstMatch
        XCTAssertTrue(door.waitForExistence(timeout: 30))
        sleep(1)
        door.tap()
        XCTAssertFalse(writeWord(app).waitForExistence(timeout: 3), "The door page replaced the landing")
    }
}
