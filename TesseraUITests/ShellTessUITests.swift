import XCTest

/// Tess's view changes on the real shell (`-shellTess`, simulator only): from the Deck she opens a door, a lift by
/// name,
/// and goes back, landing where a tap would.
@MainActor
final class ShellTessUITests: SimulatorOnlyTestCase {
    private func run(_ room: String, _ script: String, endsOn route: String) {
        let app = XCUIApplication()
        app.launchArguments = [
            "-review.sampleData",
            "On",
            "-shellProbe",
            "-demoTime",
            "18:10",
            "-shellTess",
            "enter:\(room),\(script)",
        ]
        app.launch()
        let probe = app.descendants(matching: .any)["shell.state"]
        XCTAssertTrue(probe.waitForExistence(timeout: 40))
        let there = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "label BEGINSWITH %@ AND label ENDSWITH 'changing no'", route), object: probe
        )
        XCTAssertEqual(XCTWaiter().wait(for: [there], timeout: 30), .completed, "ended on \(probe.label)")
    }

    func testSheOpensADoorAndALift() {
        run("deck", "openDoor:Bests,openItem:Bench Press", endsOn: "route deck/2/bests/")
    }

    func testSheGoesBack() {
        run("deck", "openDoor:Today,openItem:Overhead Press,goBack", endsOn: "route deck/1/today")
    }

    func testSheOpensAnHour() {
        run("lookout", "openDoor:Hours,openItem:8 PM", endsOn: "route lookout/2/hours/hours.1")
    }

    /// She opens Home's one thing by the words she reads: its own page, or its room, shows in place of Home.
    func testSheOpensTheOneThingOnHome() {
        let app = XCUIApplication()
        app.launchArguments = [
            "-review.sampleData",
            "On",
            "-shellProbe",
            "-demoTime",
            "18:10",
            "-shellTess",
            "openThing",
        ]
        app.launch()
        let probe = app.descendants(matching: .any)["shell.state"]
        XCTAssertTrue(probe.waitForExistence(timeout: 30), "Home is up")
        // What the one thing is depends on the day: today it is the groceries, in the Galley.
        let opened = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label BEGINSWITH 'route galley'"),
                                               object: probe)
        let task = app.descendants(matching: .any).matching(NSPredicate(format: "label ENDSWITH ': Task'")).firstMatch
        XCTAssertTrue(XCTWaiter().wait(for: [opened], timeout: 30) == .completed || task.exists, "It opened")
    }
}
