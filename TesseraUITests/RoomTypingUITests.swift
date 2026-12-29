import XCTest

/// Each room, at rest and then with a field open: does it still answer?
@MainActor
final class RoomTypingUITests: SimulatorOnlyTestCase {
    private func type(in room: String) {
        let app = XCUIApplication()
        app.launchArguments = ["-demo", "-demoTime", "18:10", "-shellWalk", room]
        app.launch()
        sleep(12)
        let tess = app.buttons["Tess"].firstMatch
        XCTAssertTrue(tess.waitForExistence(timeout: 30), "Tess in \(room)")
        let start = Date()
        // In a room Tess opens her words first; Write is the one that types.
        tess.tap()
        let write = app.buttons["Write"].firstMatch
        XCTAssertTrue(write.waitForExistence(timeout: 15), "Write in \(room)")
        write.tap()
        let field = app.textFields.firstMatch
        let entry = field
        XCTAssertTrue(entry.waitForExistence(timeout: 15), "field in \(room)")
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 15), "keyboard in \(room)")
        app.typeText("Hello Tess")
        let value = (field.exists ? field.value : entry.value) as? String
        print("TYPED \(room) [\(value ?? "nil")] after \(Int(Date().timeIntervalSince(start))) s")
        XCTAssertEqual(value?.contains("Hello Tess"), true, "typed in \(room)")
        sleep(20)
        let still = (field.exists ? field.value : entry.value) as? String
        print("STILL \(room) [\(still ?? "nil")]")
    }

    /// The room's own field, from its foot.
    private func typeOwn(_ room: String, foot: String) {
        let app = XCUIApplication()
        app.launchArguments = ["-demo", "-demoTime", "18:10", "-shellWalk", room]
        app.launch()
        sleep(12)
        let word = app.buttons.matching(NSPredicate(format: "label BEGINSWITH[c] %@", foot)).firstMatch
        XCTAssertTrue(word.waitForExistence(timeout: 30), "\(foot) in \(room)")
        word.tap()
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 15), "keyboard in \(room)")
        app.typeText("12 for lunch")
        sleep(20)
        let held = app.descendants(matching: .any)
            .matching(NSPredicate(format: "value CONTAINS '12 for lunch'")).firstMatch
        print("OWN \(room) \(held.waitForExistence(timeout: 10))")
        XCTAssertTrue(held.exists, "the field in \(room) holds what was typed")
    }

    func testNotesOwnField() {
        typeOwn("log", foot: "Write, ")
    }

    func testPurseOwnField() {
        typeOwn("purse", foot: "Log, ")
    }

    func testLookout() {
        type(in: "lookout")
    }

    func testPurse() {
        type(in: "purse")
    }

    func testNotes() {
        type(in: "log")
    }

    func testDeck() {
        type(in: "deck")
    }

    func testGalley() {
        type(in: "galley")
    }

    func testWatch() {
        type(in: "watch")
    }
}
