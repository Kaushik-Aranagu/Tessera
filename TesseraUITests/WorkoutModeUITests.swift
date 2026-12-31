import XCTest

/// The whole-blackboard workout mode (sheets 327 to 331): opened by holding Start on the Deck, plain taps reach the
/// controls, and no two slots overlap (the t67 check as a frame test), in paper and black and at the largest type.
@MainActor
final class WorkoutModeUITests: SimulatorOnlyTestCase {
    /// `direct` opens the first routine's workout at launch (`-openWorkout`, in pounds); otherwise the app opens on
    /// the Deck, for the hold on Start.
    /// `scene` plays one of sheet 413's (`WorkoutTalkWalk`), with made-up words.
    private func launch(look: String = "Porcelain", type: String? = nil, direct: Bool = true,
                        scene: String? = nil) -> XCUIApplication
    {
        let app = XCUIApplication()
        var arguments = ["-demoTime", "18:10", "-workoutChalk", "-theme", look]
        arguments += direct ? ["-openWorkout", "-massUnit", "lb"] : ["-trainingLanding", "-demo", "-resetDemo"]
        if let type {
            arguments += ["-UIPreferredContentSizeCategoryName", type]
        }
        if let scene {
            arguments += ["-talkWalk", scene, "-demo", "-resetDemo"]
        }
        app.launchArguments = arguments
        app.launch()
        let ready = direct ? "mode.verb" : "Deck"
        XCTAssertTrue(app.descendants(matching: .any)[ready].firstMatch.waitForExistence(timeout: 30), "\(ready) is up")
        return app
    }

    /// Holding Start (500 ms) opens the mode.
    private func holdStart(_ app: XCUIApplication) {
        let foot = app.descendants(matching: .any).matching(
            NSPredicate(format: "label BEGINSWITH 'Start, ' OR label BEGINSWITH 'Pick up, '")
        ).firstMatch
        XCTAssertTrue(foot.waitForExistence(timeout: 10), "The foot carries Start")
        // Start needs the 500 ms hold; Pick up (a workout already under way) is a plain tap.
        if foot.label.hasPrefix("Start, ") {
            foot.press(forDuration: 0.9)
        } else {
            foot.tap()
        }
        XCTAssertTrue(app.descendants(matching: .any)["mode.verb"].waitForExistence(timeout: 10), "The mode opened")
    }

    private func element(_ app: XCUIApplication, _ id: String) -> XCUIElement {
        app.descendants(matching: .any)[id].firstMatch
    }

    /// Every named slot that exists must sit inside the screen and clear of every other.
    private func assertNoOverlap(_ app: XCUIApplication, _ ids: [String], file: StaticString = #filePath,
                                 line: UInt = #line)
    {
        let screen = app.windows.firstMatch.frame
        var frames: [(String, CGRect)] = []
        for id in ids {
            let found = element(app, id)
            guard found.exists else { continue }
            frames.append((id, found.frame))
        }
        XCTAssertGreaterThan(frames.count, 5, "Slots were found", file: file, line: line)
        for (id, frame) in frames {
            XCTAssertTrue(screen.insetBy(dx: -1, dy: -1).contains(frame), "\(id) \(frame) leaves the screen",
                          file: file, line: line)
        }
        for first in frames.indices {
            for second in frames.indices where second > first {
                let overlap = frames[first].1.intersection(frames[second].1)
                XCTAssertTrue(overlap.isNull || overlap.width < 1 || overlap.height < 1,
                              "\(frames[first].0) and \(frames[second].0) overlap at \(overlap)", file: file,
                              line: line)
            }
        }
    }

    private static let setSlots = [
        "mode.title", "mode.hold", "mode.clock", "mode.doneAbout", "mode.ear", "mode.chips",
        "mode.lastTime", "mode.estimate", "mode.verb", "mode.tess",
    ]
    private static let restSlots = [
        "mode.title", "mode.hold", "mode.clock", "mode.doneAbout", "mode.ear", "mode.restNext", "mode.loadNext",
        "mode.howFelt", "mode.felt.easy", "mode.felt.right", "mode.felt.hard", "mode.verb", "mode.tess",
    ]

    /// Holding Start on the Deck opens the mode (when the demo offers Start).
    func testHoldStartOpensTheMode() {
        let app = launch(direct: false)
        holdStart(app)
    }

    /// Plain taps reach the controls: the verb logs the set, the rest asks how it felt, Easy leaves a receipt.
    func testPlainTapsReachTheControls() {
        let app = launch()
        element(app, "mode.verb").tap()
        XCTAssertTrue(element(app, "mode.howFelt").waitForExistence(timeout: 5), "The rest asks how it felt")
        element(app, "mode.felt.easy").tap()
        XCTAssertTrue(element(app, "mode.receipt").waitForExistence(timeout: 3), "Easy leaves a receipt")
        XCTAssertTrue(element(app, "mode.receipt").label.hasPrefix("Easy"), "The receipt names the word")
    }

    func testNoSlotOverlapsInPaperAndBlack() {
        for look in ["Porcelain", "Obsidian"] {
            let app = launch(look: look)
            assertNoOverlap(app, Self.setSlots)
            element(app, "mode.verb").tap()
            XCTAssertTrue(element(app, "mode.howFelt").waitForExistence(timeout: 5))
            assertNoOverlap(app, Self.restSlots)
            app.terminate()
        }
    }

    func testNoSlotOverlapsAtTheLargestType() {
        let app = launch(type: "UICTContentSizeCategoryAccessibilityXXXL")
        assertNoOverlap(app, Self.setSlots)
        element(app, "mode.verb").tap()
        XCTAssertTrue(element(app, "mode.howFelt").waitForExistence(timeout: 5))
        assertNoOverlap(app, Self.restSlots)
    }

    func testScreenshotsForReview() {
        for (look, type) in [
            ("Porcelain", nil),
            ("Obsidian", nil),
            ("Porcelain", "UICTContentSizeCategoryAccessibilityXXXL"),
        ] {
            let app = launch(look: look, type: type)
            attach(app, "set \(look) \(type ?? "default")")
            element(app, "mode.verb").tap()
            _ = element(app, "mode.howFelt").waitForExistence(timeout: 5)
            attach(app, "rest \(look) \(type ?? "default")")
            element(app, "mode.felt.easy").tap()
            attach(app, "felt \(look) \(type ?? "default")")
            app.terminate()
        }
    }

    /// The Undo receipt takes a plain tap (sheet 354: it must sit above the touch surface): log a set, tap Undo, and
    /// the
    /// rest screen is gone and the set is back to do.
    func testUndoReceiptTakesAPlainTapAndTakesTheSetBack() {
        let app = launch()
        let verb = element(app, "mode.verb")
        XCTAssertEqual(verb.label, "Done", "A set to do")
        verb.tap()
        XCTAssertTrue(element(app, "mode.howFelt").waitForExistence(timeout: 5), "The rest asks how it felt")
        let undo = element(app, "mode.undo")
        XCTAssertTrue(undo.waitForExistence(timeout: 3), "The receipt offers Undo")
        XCTAssertTrue(undo.isHittable, "Undo can be tapped: nothing sits above it")
        undo.tap()
        XCTAssertTrue(element(app, "mode.lastTime").waitForExistence(timeout: 5), "Back on the set")
        XCTAssertFalse(element(app, "mode.howFelt").exists, "The rest is gone")
        XCTAssertEqual(element(app, "mode.verb").label, "Done", "The set is to do again")
        XCTAssertEqual(element(app, "mode.receipt").label, "Taken back")
    }

    /// The Felt receipt has Undo too: it puts the next weight back.
    func testFeltReceiptUndoPutsTheWeightBack() {
        let app = launch()
        element(app, "mode.verb").tap()
        XCTAssertTrue(element(app, "mode.howFelt").waitForExistence(timeout: 5))
        let before = element(app, "mode.restNext").label
        element(app, "mode.felt.easy").tap()
        XCTAssertTrue(element(app, "mode.receipt").label.hasPrefix("Easy"), "The receipt names the word")
        let undo = element(app, "mode.undo")
        XCTAssertTrue(undo.waitForExistence(timeout: 3), "Felt can be taken back")
        XCTAssertTrue(undo.isHittable)
        undo.tap()
        XCTAssertEqual(element(app, "mode.receipt").label, "Felt taken back")
        XCTAssertEqual(element(app, "mode.restNext").label, before, "The next weight is back")
    }

    // MARK: Talking (sheet 413)

    /// "80 for 8" is logged with its Undo in reach, and the scene's Undo takes it back.
    func testASaidSetIsLoggedAndTakenBack() {
        let app = launch(scene: "workoutset")
        let receipt = element(app, "mode.receipt")
        expect(receipt, label: "80 \u{00D7} 8", within: 25)
        XCTAssertTrue(element(app, "mode.undo").exists, "One Undo")
        expect(receipt, label: "Taken back", within: 12)
    }

    /// "848" is asked about on the rest, nothing overlaps, and Yes logs it.
    func testAHeardSetIsAskedAbout() {
        let app = launch(scene: "workoutasked")
        let yes = element(app, "mode.yes")
        XCTAssertTrue(yes.waitForExistence(timeout: 30), "She asks")
        assertNoOverlap(app, ["mode.title", "mode.hold", "mode.clock", "mode.doneAbout", "mode.ear", "mode.ask",
                              "mode.option.0", "mode.yes", "mode.no", "mode.verb", "mode.tess"])
        XCTAssertTrue(yes.isHittable && element(app, "mode.no").isHittable, "Yes and No take a plain tap")
        yes.tap()
        expect(element(app, "mode.receipt"), label: "80 \u{00D7} 8", within: 5)
    }

    /// A whole lift left out has one Undo.
    func testASkippedLiftComesBack() {
        let app = launch(scene: "workoutskip")
        let receipt = element(app, "mode.receipt")
        let skipped = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label ENDSWITH ' skipped'"),
                                                object: element(app, "mode.words"))
        XCTAssertEqual(XCTWaiter.wait(for: [skipped], timeout: 35), .completed, "Her line says which lift was left out")
        XCTAssertEqual(receipt.label, "Skipped")
        expect(receipt, label: "Taken back", within: 12)
    }

    private func expect(_ element: XCUIElement, label: String, within seconds: TimeInterval,
                        file: StaticString = #filePath, line: UInt = #line)
    {
        let says = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label == %@", label), object: element)
        XCTAssertEqual(XCTWaiter.wait(for: [says], timeout: seconds), .completed, "\(element) never said \(label)",
                       file: file, line: line)
    }

    private func attach(_ app: XCUIApplication, _ name: String) {
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }
}
