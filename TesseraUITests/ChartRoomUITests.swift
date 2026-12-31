import XCTest

/// The Chart room's controls take plain taps (QA G13): Say plays a sentence as a ghost, Allow on the wine line sets
/// the widening patch, and Undo on the receipt takes it back. Opened in the standing shell from Bridge (`-shellWalk
/// chart`: the dial reel only exposes rows near its centre).
/// Simulator only.
@MainActor
final class ChartRoomUITests: SimulatorOnlyTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    private func launchInChartRoom() -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-demoTime", "18:10", "-resetChart", "-shellProbe", "-shellWalk", "chart"]
        app.launch()
        let ask = XCUIApplication(bundleIdentifier: "com.apple.springboard").buttons["Don’t Allow"]
        if ask.waitForExistence(timeout: 4) {
            ask.tap()
        }
        XCTAssertTrue(app.buttons["Say, what to build"].waitForExistence(timeout: 20), "The Chart room is open")
        return app
    }

    /// Waits until an element can take a tap (the page it sits on has settled).
    private func waitHittable(_ element: XCUIElement, timeout: TimeInterval = 15, _ what: String) {
        let hittable = NSPredicate(format: "exists == true AND isHittable == true")
        let wait = XCTNSPredicateExpectation(predicate: hittable, object: element)
        XCTAssertEqual(XCTWaiter().wait(for: [wait], timeout: timeout), .completed, "\(what) is ready")
    }

    /// Says the next sentence and waits for it to set: its receipt's Undo is the sign (never a fixed sleep).
    private func say(_ app: XCUIApplication, setsAs undo: Bool = true) {
        let word = app.buttons["Say, what to build"]
        waitHittable(word, "The Say word")
        word.tap()
        if undo {
            XCTAssertTrue(app.buttons["Undo"].waitForExistence(timeout: 15), "The change set and has its Undo")
        }
    }

    func testSayAllowAndUndoTakePlainTaps() {
        let app = launchInChartRoom()
        // The blank room shows the empty places by name.
        XCTAssertTrue(app.descendants(matching: .any)["Keystone, empty"].exists)
        say(app)
        say(app)
        say(app)
        let empty = app.descendants(matching: .any)["Keystone, empty"]
        if empty.exists {
            // Diagnostics for the log: what the screen holds, and a picture.
            let lines = app.debugDescription.split(separator: "\n").filter {
                $0.contains("StaticText") || $0.contains("Button")
            }
            print("CHART-DEBUG", lines.joined(separator: "\n"))
            let shot = XCTAttachment(screenshot: app.screenshot())
            shot.lifetime = .keepAlways
            add(shot)
        }
        XCTAssertFalse(empty.exists, "The keystone set")
        app.buttons["Say, what to build"].tap()
        let allow = app.buttons["chart.allow"]
        XCTAssertTrue(allow.waitForExistence(timeout: 15), "The reach line shows Allow once the drying line ends")
        XCTAssertTrue(allow.exists, "It waits for Allow")
        allow.tap()
        // Undo is up for 10 s, so it is taken first: on a busy Mac the other checks alone can outlast it. That it does
        // stay the 10 s is `ChartTellTests.theReceiptKeepsItsUndoForTenSeconds`.
        let undo = app.buttons.matching(NSPredicate(format: "label ==[c] %@", "Undo")).firstMatch
        XCTAssertTrue(undo.waitForExistence(timeout: 5), "Allow set the patch and the receipt has Undo")
        let hasWatered = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Watered")).firstMatch.exists
        undo.tap()
        XCTAssertTrue(hasWatered, "The action word became Watered")
        XCTAssertFalse(allow.exists, "The change that waited for Allow is gone")
        XCTAssertTrue(app.buttons["Say, what to build"].waitForExistence(timeout: 5), "Undo took the word back")
    }

    /// A made room's widget and its word turn on a swipe like every room's, a tap on a card picks the widget, and one
    /// on the lines beside the word picks the Line.
    func testTheWidgetAndTheWordTurnOnASwipeAndATapStillPicks() {
        let app = XCUIApplication()
        app.launchArguments = ["-demoTime", "18:10", "-resetChart", "-chartSentences", "12", "-shellProbe",
                               "-shellWalk", "chart"]
        app.launch()
        let ask = XCUIApplication(bundleIdentifier: "com.apple.springboard").buttons["Don’t Allow"]
        if ask.waitForExistence(timeout: 4) {
            ask.tap()
        }
        let probe = app.descendants(matching: .any)["shell.state"]
        func wait(_ format: String, _ words: String, _ element: XCUIElement, _ timeout: TimeInterval = 5) {
            let shown = XCTNSPredicateExpectation(predicate: NSPredicate(format: format, words), object: element)
            XCTAssertEqual(XCTWaiter().wait(for: [shown], timeout: timeout), .completed,
                           "\(words); the shell is at \(probe.label)")
        }
        wait("label BEGINSWITH 'route chart/0' AND label ENDSWITH %@", "changing no", probe, 90)
        let origin = app.coordinate(withNormalizedOffset: .zero)
        func swipe(x: CGFloat, y: CGFloat, by step: CGFloat) {
            let start = origin.withOffset(CGVector(dx: x, dy: y))
            start.press(forDuration: 0.05, thenDragTo: start.withOffset(CGVector(dx: step, dy: 0)))
        }
        // From the words, back again, then from the picture at the right.
        for (x, step, shown) in [(200.0, -150.0, 1), (90.0, 150.0, 0), (338.0, -150.0, 1)] {
            swipe(x: x, y: 484, by: step)
            wait("label CONTAINS %@", "widget \(shown),", probe)
        }
        swipe(x: 180, y: 144, by: -120)
        wait("label CONTAINS %@", "switcher 1,", probe)
        let picked = { (place: String) in
            app.descendants(matching: .any)
                .matching(NSPredicate(format: "label CONTAINS %@", "what to change about the \(place)")).firstMatch
        }
        let say = app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH 'Watered'")).firstMatch
        XCTAssertTrue(say.waitForExistence(timeout: 5), "The foot shows Watered")
        // The foot turns to Say, whose line names the place he picked.
        let foot = say.coordinate(withNormalizedOffset: CGVector(dx: 0.7, dy: 0.5))
        foot.press(forDuration: 0.05, thenDragTo: foot.withOffset(CGVector(dx: -90, dy: 0)))
        origin.withOffset(CGVector(dx: 120, dy: 484)).tap()
        XCTAssertTrue(picked("widget").waitForExistence(timeout: 4), "A tap on a card picks the widget")
        origin.withOffset(CGVector(dx: 300, dy: 124)).tap()
        XCTAssertTrue(picked("line").waitForExistence(timeout: 4), "A tap beside the word picks the Line")
    }

    /// A thing made by typing, then its first entry typed in the room that was just made (`-rehearse coffee` types both
    /// and a script answers). The first recording froze as the second line opened.
    func testASecondSentenceIsTypedInTheRoomThatWasJustMade() {
        let app = XCUIApplication()
        app.launchArguments = ["-demoTime", "18:10", "-rehearse", "coffee", "-shellWalk", "chart"]
        app.launch()
        let ask = XCUIApplication(bundleIdentifier: "com.apple.springboard").buttons["Don’t Allow"]
        if ask.waitForExistence(timeout: 4) {
            ask.tap()
        }
        let block = app.descendants(matching: .any)["chart.block"]
        XCTAssertTrue(block.waitForExistence(timeout: 60), "Coffee was made")
        let hasTwo = NSPredicate(format: "label BEGINSWITH %@", "2")
        let wait = XCTNSPredicateExpectation(predicate: hasTwo, object: block)
        XCTAssertEqual(XCTWaiter().wait(for: [wait], timeout: 60), .completed, "The second sentence added two cups")
    }

    /// Sheet 375: the dial's focused door opens the plant's plain page, and its back word comes back to the room.
    func testADoorOpensThePlainPageAndTheBackWordComesBack() {
        let app = XCUIApplication()
        app.launchArguments = [
            "-demoTime",
            "18:10",
            "-resetChart",
            "-chartPlantDoors",
            "-shellProbe",
            "-shellWalk",
            "chart",
        ]
        app.launch()
        let ask = XCUIApplication(bundleIdentifier: "com.apple.springboard").buttons["Don’t Allow"]
        if ask.waitForExistence(timeout: 4) {
            ask.tap()
        }
        XCTAssertTrue(app.buttons["Say, what to build"].waitForExistence(timeout: 90), "The Chart room is open")
        let door = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Orchid")).firstMatch
        XCTAssertTrue(door.waitForExistence(timeout: 15), "The thirsty plant's door is the dial's focus")
        door.tap()
        XCTAssertTrue(app.descendants(matching: .any)["chart.plainPage"].waitForExistence(timeout: 10),
                      "The door opened the plant's plain page")
        let back = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Back to")).firstMatch
        XCTAssertTrue(back.waitForExistence(timeout: 5), "The page has a back word")
        back.tap()
        XCTAssertTrue(
            app.buttons["Say, what to build"].waitForExistence(timeout: 10),
            "The back word came back to the room"
        )
    }

    /// Sheets 378, 379: on the orchid's page the plum routine link pushes the routine page with "Orchid" as its back
    /// word.
    func testTheRoutineLinkPushesTheRoutineWithOrchidAsItsBackWord() {
        let app = XCUIApplication()
        app.launchArguments = ["-demoTime", "18:10", "-resetChart", "-chartPlantDoors", "-chartMistedPart",
                               "-shellProbe", "-shellWalk", "chart"]
        app.launch()
        let ask = XCUIApplication(bundleIdentifier: "com.apple.springboard").buttons["Don’t Allow"]
        if ask.waitForExistence(timeout: 4) {
            ask.tap()
        }
        XCTAssertTrue(app.buttons["Say, what to build"].waitForExistence(timeout: 90), "The Chart room is open")
        let door = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Orchid")).firstMatch
        XCTAssertTrue(door.waitForExistence(timeout: 15))
        door.tap()
        XCTAssertTrue(app.descendants(matching: .any)["chart.plainPage"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.buttons["chart.routineLink"].waitForExistence(timeout: 15), "The routine name is a link")
        // The store keeps the step's state between runs, so the test reads where the line starts and expects a toggle.
        let lineQuery = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", "Last misted"))
        XCTAssertTrue(lineQuery.firstMatch.waitForExistence(timeout: 10), "The orchid's page has the Last misted line")
        let wasToday = lineQuery.firstMatch.label.contains("today")
        app.buttons["chart.routineLink"].tap()
        let back = app.buttons["Back to Orchid"]
        XCTAssertTrue(back.waitForExistence(timeout: 10), "The routine page's back word is Orchid")
        // Checking the step off (a tap on its row) is read by the orchid's line when he comes back.
        let step = app.descendants(matching: .any).matching(NSPredicate(
            format: "label BEGINSWITH %@",
            "Mist the orchid"
        ))
        .firstMatch
        if step.waitForExistence(timeout: 5) {
            // The pushed page is ready when its row takes a tap; the check is done when the row says so.
            waitHittable(step, "The step row")
            step.tap()
            let checked = NSPredicate(format: "label CONTAINS[c] %@ OR value CONTAINS[c] %@", "done", "checked")
            _ = XCTWaiter().wait(for: [XCTNSPredicateExpectation(predicate: checked, object: step)], timeout: 3)
        }
        // Checking the step off updates the orchid's line: proven on a real engine in ChartPagesTests
        // (`theOrchidsLineReadsNeverThenTodayAfterItsRoutineStepIsChecked`). The routine page's own check control is
        // Builder B's, so this test goes no further than the push and its back word.
        back.tap()
        XCTAssertTrue(app.descendants(matching: .any)["chart.plainPage"].waitForExistence(timeout: 10),
                      "The back word came back to the orchid's page")
        let word = wasToday ? "never" : "today"
        let updated = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "label BEGINSWITH %@ AND label CONTAINS %@", "Last misted", word),
            object: lineQuery.firstMatch
        )
        XCTAssertEqual(XCTWaiter().wait(for: [updated], timeout: 10), .completed,
                       "Checking the step toggled the orchid's line to \(word)")
    }
}
