import XCTest

/// QA rule G13 and the gesture policy (docs/design/gesture-policy.md): in every room a plain tap still reaches its
/// button, and a twitch or a short slow wiggle commits nothing (no page turn, no row action, no Undo). Runs from the
/// TesseraUITests scheme, on the simulator only, like the other UI tests.
@MainActor
final class GestureStabilityUITests: SimulatorOnlyTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    /// The rooms Home opens by `-openLink`. The shell holds some of them, and Back leaves those; the others open on
    /// their own page with a Close word.
    private static let rooms: [(link: String, shell: String?)] = [
        ("pantry", nil), ("recipes", "galley"), ("groceries", nil), ("lists", nil), ("notes", "log"),
        ("review", "watch"),
    ]

    private func launch(_ link: String) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-review.sampleData", "On", "-demoTime", "18:10", "-shellProbe", "-openLink", link]
        app.launch()
        let ask = XCUIApplication(bundleIdentifier: "com.apple.springboard").buttons["Don’t Allow"]
        if ask.waitForExistence(timeout: 6) {
            ask.tap()
        }
        return app
    }

    /// The word that leaves the room: Close on its own page, Back to Bridge in the shell.
    private func leave(_ app: XCUIApplication, _ shell: String?) -> XCUIElement {
        app.buttons.matching(NSPredicate(format: "label ==[c] %@", shell == nil ? "Close" : "Back to Bridge"))
            .firstMatch
    }

    /// The room is up: its page, or its landing in the shell and nothing deeper.
    private func isOpen(_ app: XCUIApplication, _ shell: String?) -> Bool {
        guard let shell else { return leave(app, nil).exists }
        return app.descendants(matching: .any)["shell.state"].label.hasPrefix("route \(shell)/0")
    }

    private func waitOpen(_ app: XCUIApplication, _ link: String, _ shell: String?) {
        XCTAssertTrue(leave(app, shell).waitForExistence(timeout: 30), "\(link) opened")
        sleep(2)
        XCTAssertTrue(isOpen(app, shell), "\(link) is the room on screen")
    }

    /// A drag of `dx` by `dy` points at a given speed, from the middle of the screen's content.
    private func wiggle(_ app: XCUIApplication, dx: CGFloat, dy: CGFloat, velocity: XCUIGestureVelocity = .slow) {
        let from = app.coordinate(withNormalizedOffset: CGVector(dx: 0.6, dy: 0.55))
        from.press(forDuration: 0.05, thenDragTo: from.withOffset(CGVector(dx: dx, dy: dy)),
                   withVelocity: velocity, thenHoldForDuration: 0)
    }

    /// A short slow sideways wiggle (the kind a thumb makes while it scrolls or taps) changes nothing in any room.
    func testAShortSidewaysWiggleCommitsNothingInAnyRoom() {
        for room in Self.rooms {
            let app = launch(room.link)
            waitOpen(app, room.link, room.shell)
            wiggle(app, dx: -36, dy: 4)
            wiggle(app, dx: 36, dy: -4)
            sleep(1)
            XCTAssertTrue(isOpen(app, room.shell), "\(room.link) still open after a wiggle")
            XCTAssertFalse(app.buttons["UNDO"].exists, "a wiggle in \(room.link) committed something")
            app.terminate()
        }
    }

    /// A plain tap reaches the button in every room: the word that leaves it does.
    func testAPlainTapReachesItsButtonInEveryRoom() {
        for room in Self.rooms {
            let app = launch(room.link)
            waitOpen(app, room.link, room.shell)
            let leave = leave(app, room.shell)
            // Scroll a little first: a tap right after a scroll must still count once the scroll has settled.
            wiggle(app, dx: 0, dy: -120, velocity: .default)
            sleep(1)
            leave.tap()
            let gone = NSPredicate(format: "exists == false")
            expectation(for: gone, evaluatedWith: leave)
            waitForExpectations(timeout: 10)
            app.terminate()
        }
    }

    /// A diagonal drag is a scroll, not a swipe: it never opens anything on the Watch.
    func testADiagonalDragIsAScrollNotASwipe() {
        var app = launch("review")
        // The first launch after an install fills in the sample and starts Home again, which drops the launch link.
        if !leave(app, "watch").waitForExistence(timeout: 20) {
            app.terminate()
            app = launch("review")
        }
        waitOpen(app, "review", "watch")
        wiggle(app, dx: -80, dy: -70)
        sleep(1)
        XCTAssertTrue(isOpen(app, "watch"), "the Watch is still open")
        XCTAssertFalse(app.buttons["UNDO"].exists, "a diagonal drag committed something")
    }

    /// A real swipe still commits: a Done swipe on the Tasks lead finishes it and Tess offers UNDO. The policy only
    /// ever makes swipes steadier, never dead.
    func testATasksDoneSwipeStillCommitsAndOffersUndo() {
        let app = XCUIApplication()
        app.launchArguments = ["-demo", "-demoTime", "18:10", "-resetDemo",
                               "-review.tasksApp", "On", "-review.landingPages", "On"]
        app.launch()
        let apps = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "To do"))
        // The list shows three rows at a time and To do sits just before Settings, so turn it until To do is there.
        let list = app.descendants(matching: .any)["Apps"]
        XCTAssertTrue(list.waitForExistence(timeout: 30), "the apps list is on screen")
        for _ in 0 ..< 9 where !apps.firstMatch.exists {
            let from = list.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.3))
            from.press(forDuration: 0.05, thenDragTo: from.withOffset(CGVector(dx: 0, dy: 44)))
            sleep(1)
        }
        XCTAssertTrue(apps.firstMatch.exists, "the apps list has To do")
        let doIt = app.buttons.matching(NSPredicate(format: "label ==[c] %@", "Do it")).firstMatch
        // The first tap brings To do to the middle of the list; the next opens it.
        for _ in 0 ..< 3 where !doIt.exists {
            apps.firstMatch.tap()
            _ = doIt.waitForExistence(timeout: 4)
        }
        XCTAssertTrue(doIt.exists, "the Tasks landing opened")
        // The lead is the large row above Do it; swipe it right, slowly and well past the arm distance.
        let lead = app.buttons.allElementsBoundByIndex.first {
            $0.frame.minY > 120 && $0.frame.maxY < doIt.frame.minY && $0.frame.width > 250 && $0.frame.height > 40
        }
        XCTAssertNotNil(lead, "the lead row is on the landing")
        guard let lead else { return }
        let grab = lead.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.5))
        grab.press(forDuration: 0.05, thenDragTo: grab.withOffset(CGVector(dx: 220, dy: 0)),
                   withVelocity: .slow, thenHoldForDuration: 0.1)
        let undo = app.buttons.matching(NSPredicate(format: "label ==[c] %@", "Undo")).firstMatch
        XCTAssertTrue(undo.waitForExistence(timeout: 6), "a Done swipe commits and offers Undo")
    }
}
