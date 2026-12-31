import XCTest

/// Sheet 284 on the Lookout (`-shellRoom deck`): plain taps reach a door, a row and back; the Door title goes across to
/// the next door; the Nav word reads Doors on a door page and the door's name on an item page. Simulator only.
@MainActor
final class LookoutLevelsUITests: SimulatorOnlyTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    private func launch(_ extra: [String] = []) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-shellRoom", "lookout", "-shellProbe", "-demo", "-demoTime", "18:10"] + extra
        app.launch()
        return app
    }

    private func settled(_ app: XCUIApplication, timeout: TimeInterval = 5) -> String {
        let probe = app.descendants(matching: .any)["shell.state"]
        XCTAssertTrue(probe.waitForExistence(timeout: 20), "The state probe is on screen")
        let rest = NSPredicate(format: "label ENDSWITH 'changing no'")
        let expectation = XCTNSPredicateExpectation(predicate: rest, object: probe)
        XCTAssertEqual(XCTWaiter().wait(for: [expectation], timeout: timeout), .completed, "The change ends")
        return probe.label
    }

    private func openDoor(_ app: XCUIApplication, _ name: String) {
        let door = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", name)).firstMatch
        XCTAssertTrue(door.waitForExistence(timeout: 20), "The dial shows \(name)")
        sleep(1)
        door.tap()
        XCTAssertTrue(app.descendants(matching: .any)["shell.doorTitle"].waitForExistence(timeout: 4), "\(name) opened")
    }

    private func firstRow(_ app: XCUIApplication) -> XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH 'shell.row.'")).firstMatch
    }

    private func still(_ app: XCUIApplication, _ name: String) {
        guard let folder = ProcessInfo.processInfo.environment["STILLS_DIR"] else { return }
        sleep(2)
        try? app.screenshot().pngRepresentation
            .write(to: URL(fileURLWithPath: folder).appendingPathComponent("\(name).png"))
    }

    private func walk(_ tag: String, _ extra: [String] = []) {
        let app = launch(extra)
        openDoor(app, "Hours")
        XCTAssertTrue(settled(app).hasPrefix("route lookout/1/hours"))
        still(app, "\(tag)-1-hours")
        let row = firstRow(app)
        XCTAssertTrue(row.waitForExistence(timeout: 4), "The door page has rows")
        row.tap()
        XCTAssertTrue(app.descendants(matching: .any)["shell.itemTitle"].waitForExistence(timeout: 4), "An hour page")
        XCTAssertTrue(settled(app).hasPrefix("route lookout/2/hours/"))
        still(app, "\(tag)-2-hour")
        app.buttons["Back to Hours"].tap()
        let title = app.descendants(matching: .any)["shell.doorTitle"]
        for door in ["outside", "tonight", "week", "air", "sky"] {
            XCTAssertTrue(title.waitForExistence(timeout: 4))
            title.swipeLeft()
            sleep(1)
            XCTAssertTrue(settled(app).hasPrefix("route lookout/1/\(door)"), "Across goes to \(door)")
            still(app, "\(tag)-1-\(door)")
        }
        firstRow(app).tap()
        XCTAssertTrue(
            app.descendants(matching: .any)["shell.itemTitle"].waitForExistence(timeout: 4),
            "The sunset page"
        )
        still(app, "\(tag)-2-sky")
        app.buttons["Back to Sky"].tap()
        XCTAssertTrue(app.buttons["Back to Doors"].waitForExistence(timeout: 4))
        app.buttons["Back to Doors"].tap()
        XCTAssertTrue(app.buttons["Back to Bridge"].waitForExistence(timeout: 4), "Back on the landing")
    }

    func testEveryDoorAndAnHourAndBack() {
        walk("default")
    }

    func testTheSameAtTheLargestText() {
        walk("ax5", ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"])
    }

    func testTheReduceMotionPathOpensARow() {
        let app = launch(["-shellReduceMotion"])
        openDoor(app, "Hours")
        let row = firstRow(app)
        XCTAssertTrue(row.waitForExistence(timeout: 4))
        row.tap()
        XCTAssertTrue(app.descendants(matching: .any)["shell.itemTitle"].waitForExistence(timeout: 3))
    }
}
