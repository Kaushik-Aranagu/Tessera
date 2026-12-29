import XCTest

/// "848" heard in a workout: "80 for 8?" waits, and a tap on the set saves it with Undo, in the bar and on Home.
@MainActor
final class HeardSetUITests: SimulatorOnlyTestCase {
    func testATapSavesTheSet() {
        let app = launch("heardset")
        let set = app.buttons["heardSet.0"]
        XCTAssertTrue(set.waitForExistence(timeout: 40), "She asks\n\(app.debugDescription)")
        XCTAssertGreaterThanOrEqual(set.frame.height, 44)
        XCTAssertGreaterThanOrEqual(set.frame.width, 44)
        // It waits for him, longer than any line does.
        sleep(12)
        XCTAssertTrue(set.exists, "The question stays")
        set.tap()
        XCTAssertTrue(app.buttons.matching(identifier: "Undo").firstMatch.waitForExistence(timeout: 5))
        XCTAssertFalse(set.exists)
    }

    func testAReplySavesTheSetOnHome() {
        let app = launch("homeheardset")
        let reply = app.buttons["80 for 8"]
        XCTAssertTrue(reply.waitForExistence(timeout: 40), "It is one of her replies\n\(app.debugDescription)")
        reply.tap()
        let end = app.buttons["That's all"]
        XCTAssertTrue(end.waitForExistence(timeout: 5))
        end.tap()
        XCTAssertTrue(app.buttons.matching(identifier: "Undo").firstMatch.waitForExistence(timeout: 5),
                      "Its Undo is beside her once the layer has closed")
    }

    private func launch(_ scene: String) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-demo", "-demoTime", "18:10", "-resetDemo", "-talkWalk", scene]
        app.launch()
        return app
    }
}
