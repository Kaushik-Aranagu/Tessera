import XCTest

/// Sheet 283 v5 through Home: Bridge and every room in the one standing shell. Bridge to a room and back (no page
/// slides), a door and back with the keystone the same view and the state restored, the back pull, a row swipe, the
/// foot action's drag and the one-thing hold to strike. Sample data, simulator only.
@MainActor
final class RootShellUITests: SimulatorOnlyTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    private func launch(_ extra: [String] = []) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-review.sampleData", "On", "-demoTime", "18:10", "-shellProbe"] + extra
        app.launch()
        let ask = XCUIApplication(bundleIdentifier: "com.apple.springboard").buttons["Don’t Allow"]
        if ask.waitForExistence(timeout: 4) {
            ask.tap()
        }
        return app
    }

    private func probe(_ app: XCUIApplication) -> XCUIElement {
        app.descendants(matching: .any)["shell.state"]
    }

    /// Waits until the shell shows `route` and is at rest.
    private func waitFor(_ app: XCUIApplication, route: String, timeout: TimeInterval = 90) {
        let predicate = NSPredicate(format: "label BEGINSWITH %@ AND label ENDSWITH 'changing no'", "route \(route)")
        let expectation = XCTNSPredicateExpectation(predicate: predicate, object: probe(app))
        XCTAssertEqual(XCTWaiter().wait(for: [expectation], timeout: timeout), .completed,
                       "The shell reached \(route); it shows \(probe(app).label)")
    }

    private func token(_ app: XCUIApplication) -> String {
        let element = app.descendants(matching: .any)["shell.keystone.token"]
        XCTAssertTrue(element.waitForExistence(timeout: 10))
        return element.label
    }

    private func pull(_ app: XCUIApplication, by distance: CGFloat) {
        let edge = app.coordinate(withNormalizedOffset: CGVector(dx: 0, dy: 0.55)).withOffset(CGVector(dx: 6, dy: 0))
        edge.press(forDuration: 0.05, thenDragTo: edge.withOffset(CGVector(dx: distance, dy: 0)))
    }

    func testBridgeToTheLogADoorAndBackThroughTheShell() {
        let app = launch(["-shellWalk", "log"])
        waitFor(app, route: "log/0")
        let wall = token(app)
        let door = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'All notes'")).firstMatch
        XCTAssertTrue(door.waitForExistence(timeout: 10), "The Log's dial shows All notes")
        door.tap()
        waitFor(app, route: "log/1/all", timeout: 10)
        XCTAssertEqual(token(app), wall, "The word wall stayed the same view through the door")
        app.buttons["Back to Doors"].tap()
        waitFor(app, route: "log/0", timeout: 10)
        XCTAssertEqual(token(app), wall, "and on the way back")
        app.buttons["Back to Bridge"].tap()
        waitFor(app, route: "bridge/0", timeout: 20)
        XCTAssertTrue(app.buttons["Settings"].firstMatch.waitForExistence(timeout: 5), "Bridge's places came back")
    }

    func testTheBackPullSettlesShortAndGoesBackLong() {
        let app = launch(["-shellWalk", "log"])
        waitFor(app, route: "log/0")
        pull(app, by: 40)
        sleep(1)
        XCTAssertTrue(probe(app).label.hasPrefix("route log/0"), "A short pull settles back in the Log")
        pull(app, by: 170)
        waitFor(app, route: "bridge/0", timeout: 10)
    }

    func testTheFootActionTurnsOnADragPastFiftySixPoints() {
        let app = launch(["-shellWalk", "log"])
        waitFor(app, route: "log/0")
        let action = app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH 'Write'"))
            .firstMatch
        XCTAssertTrue(action.waitForExistence(timeout: 10), "The Log's foot reads Write")
        let start = action.coordinate(withNormalizedOffset: CGVector(dx: 0.7, dy: 0.5))
        start.press(forDuration: 0.05, thenDragTo: start.withOffset(CGVector(dx: -90, dy: 0)))
        let next = app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH 'Speak'")).firstMatch
        XCTAssertTrue(next.waitForExistence(timeout: 3), "A drag past 56 pt turns to the next action")
    }

    /// A sideways swipe turns the widget from its words and from the picture at its right, and a swipe back returns.
    func testASidewaysSwipeTurnsTheWidgetFromAnywhereOnIt() {
        for room in ["settings", "galley"] {
            let app = launch(["-shellWalk", room])
            waitFor(app, route: "\(room)/0")
            // The words (90, 480) and the picture (338, 484), in points from the top left.
            for (x, step, shown) in [(200.0, -150.0, 1), (90.0, 150.0, 0), (338.0, -150.0, 1)] {
                let start = app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: x, dy: 484))
                start.press(forDuration: 0.05, thenDragTo: start.withOffset(CGVector(dx: step, dy: 0)))
                let turned = XCTNSPredicateExpectation(
                    predicate: NSPredicate(format: "label CONTAINS %@", "widget \(shown),"), object: probe(app)
                )
                XCTAssertEqual(XCTWaiter().wait(for: [turned], timeout: 5), .completed,
                               "\(room): a swipe from x \(x) shows item \(shown); it is \(probe(app).label)")
            }
            app.terminate()
        }
    }

    /// The Log's third note has a name with a shorter form beside it, which once trapped the app as it came in.
    func testTheLogTurnsToANoteWithALongNameAndBack() {
        let app = launch(["-shellWalk", "log"])
        waitFor(app, route: "log/0")
        let origin = app.coordinate(withNormalizedOffset: .zero)
        // One swipe on the word under the title turns "For today" to "Newest", the only window here with three notes.
        sleep(2)
        origin.withOffset(CGVector(dx: 190, dy: 108))
            .press(forDuration: 0.05, thenDragTo: origin.withOffset(CGVector(dx: 40, dy: 108)))
        sleep(2)
        for (step, shown) in [(-150.0, 1), (-150.0, 2), (150.0, 1), (-150.0, 2)] {
            let start = origin.withOffset(CGVector(dx: 200, dy: 484))
            start.press(forDuration: 0.05, thenDragTo: start.withOffset(CGVector(dx: step, dy: 0)))
            let turned = XCTNSPredicateExpectation(
                predicate: NSPredicate(format: "label CONTAINS %@", "widget \(shown),"), object: probe(app)
            )
            XCTAssertEqual(XCTWaiter().wait(for: [turned], timeout: 5), .completed,
                           "item \(shown) after a swipe; it is \(probe(app).label)")
        }
        XCTAssertEqual(app.state, .runningForeground)
    }

    /// Sheet 419: a slide down a door's page opens the row under the finger, and letting go is not a tap.
    func testASlideDownADoorsPageOpensTheRowUnderTheFinger() throws {
        let app = launch(["-shellWalk", "deck", "-shellDoor", "today"])
        waitFor(app, route: "deck/1/today")
        let rows = app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH 'shell.row.'"))
        guard rows.firstMatch.waitForExistence(timeout: 10), rows.count > 3 else {
            throw XCTSkip("Fewer than four rows on this page")
        }
        sleep(1)
        let third = app.descendants(matching: .any)[rows.element(boundBy: 2).identifier].firstMatch
        let closed = third.frame.height
        let start = rows.element(boundBy: 0).coordinate(withNormalizedOffset: CGVector(dx: 0.4, dy: 0.5))
        let end = third.coordinate(withNormalizedOffset: CGVector(dx: 0.4, dy: 0.5))
        start.press(forDuration: 0.05, thenDragTo: end, withVelocity: .slow, thenHoldForDuration: 0.3)
        sleep(1)
        XCTAssertGreaterThan(third.frame.height, closed + 10, "the third row is open")
        XCTAssertTrue(probe(app).label.hasPrefix("route deck/1/today"), "still on the page: \(probe(app).label)")
        third.tap()
        waitFor(app, route: "deck/2")
    }

    /// Swipe right is Done and swipe left is Not now, each with Tess's Undo.
    func testARowSwipesRightForDoneAndLeftForNotNow() throws {
        let app = launch(["-shellWalk", "watch", "-shellDoor", "today"])
        waitFor(app, route: "watch/1/today")
        let rows = app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH 'shell.row.'"))
        // Only rows still to do: a done one stays where it is when pulled left.
        let open = rows.matching(NSPredicate(format: "NOT (label CONTAINS ', done')"))
        guard open.firstMatch.waitForExistence(timeout: 10), open.count > 1 else {
            throw XCTSkip("Fewer than two routines are still to do in the sample data")
        }
        let first = open.element(boundBy: 0).identifier, second = open.element(boundBy: 1).identifier
        swipe(app.descendants(matching: .any)[first].firstMatch, by: 140)
        let done = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label CONTAINS 'done'"),
                                             object: app.descendants(matching: .any)[first].firstMatch)
        XCTAssertEqual(XCTWaiter().wait(for: [done], timeout: 10), .completed, "Swipe right does it for today")
        let putOff = app.descendants(matching: .any)[second].firstMatch
        swipe(putOff, by: -140)
        let gone = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"), object: putOff)
        XCTAssertEqual(XCTWaiter().wait(for: [gone], timeout: 10), .completed, "Swipe left takes it off today")
        XCTAssertTrue(probe(app).label.hasPrefix("route watch/1/today"), "Both swipes leave the page where it is")
        // "Not now" is kept on the phone for the day, past a relaunch: take it back, so the next run finds the row.
        let undo = app.buttons["Undo"]
        XCTAssertTrue(undo.waitForExistence(timeout: 5), "Tess offers Undo")
        undo.tap()
        XCTAssertTrue(putOff.waitForExistence(timeout: 10), "Undo puts it back")
    }

    private func swipe(_ row: XCUIElement, by distance: CGFloat) {
        let start = row.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        start.press(forDuration: 0.05, thenDragTo: start.withOffset(CGVector(dx: distance, dy: 0)))
    }
}
