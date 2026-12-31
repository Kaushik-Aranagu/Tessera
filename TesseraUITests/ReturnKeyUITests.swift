import XCTest

/// Kaushik, install 1: Return must finish what's typed. Ask Tess sends; the Notes line writes the note.
@MainActor
final class ReturnKeyUITests: SimulatorOnlyTestCase {
    func testReturnSendsACaptureToTess() {
        let app = XCUIApplication()
        app.launchArguments = ["-demo", "-demoTime", "18:10", "-resetDemo"]
        app.launch()
        let soul = app.buttons["Tess"]
        XCTAssertTrue(soul.waitForExistence(timeout: 15))
        sleep(2)
        soul.tap()
        // Her layer: one line to type to her.
        let entry = app.descendants(matching: .any)["Type to Tess"].firstMatch
        XCTAssertTrue(entry.waitForExistence(timeout: 8))
        entry.tap()
        sleep(1)
        app.typeText("Call the bank at 4")
        app.typeText("\n")
        // The words dry as a ghost, then land as a row: either way they're a static text, not the field.
        let landed = app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "Call the bank")).firstMatch
        XCTAssertTrue(landed.waitForExistence(timeout: 8), "Return didn't send the capture")
        sleep(3)
    }

    func testReturnWritesTheNote() {
        let app = XCUIApplication()
        app.launchArguments = ["-demo", "-demoTime", "18:10", "-resetDemo", "-openLink", "notes"]
        app.launch()
        // Notes is the Log in the shell: its foot's Write opens the line.
        let write = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Write, ")).firstMatch
        XCTAssertTrue(write.waitForExistence(timeout: 30), "The Log's foot reads Write")
        sleep(2)
        write.tap()
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 10), "The line is ready to type in")
        app.typeText("Return writes this")
        app.typeText("\n")
        // Written, not only typed: no field holds it any more, and the page says it.
        let held = app.descendants(matching: .any).matching(NSPredicate(format: "value CONTAINS %@",
                                                                        "Return writes this")).firstMatch
        expectation(for: NSPredicate(format: "exists == false"), evaluatedWith: held)
        waitForExpectations(timeout: 8)
        XCTAssertTrue(app.descendants(matching: .any)
            .matching(NSPredicate(format: "label CONTAINS[c] %@", "Return writes"))
            .firstMatch.waitForExistence(timeout: 5), "Return didn't write the note")
        sleep(2)
    }
}
