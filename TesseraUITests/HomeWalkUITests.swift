import XCTest

/// The workout walk: start the routine from the Deck's foot, log two sets, go back to the Deck with it running (Pick
/// up),
/// pick it up, finish, and come back. Snapshots name each state.
@MainActor
final class HomeWalkUITests: SimulatorOnlyTestCase {
    func testStartLogPauseResumeFinish() {
        let app = XCUIApplication()
        app.launchArguments = ["-demo", "-demoTime", "18:10", "-resetDemo", "-shellTess", "enter:deck"]
        app.launch()
        // The Deck's foot starts the workout, and a start is held.
        let start = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Start, ")).firstMatch
        XCTAssertTrue(start.waitForExistence(timeout: 25), "The Deck's foot starts today's workout")
        sleep(2)
        snap(app, "deck")
        start.press(forDuration: 0.9)
        sleep(3)
        snap(app, "live")
        // Two sets: Done logs one, Start now ends the rest between them.
        let verb = element(app, "mode.verb")
        XCTAssertTrue(verb.waitForExistence(timeout: 10), "The workout opened")
        for _ in 0 ..< 3 {
            verb.tap()
            sleep(3)
        }
        snap(app, "logged")
        // The title leaves the workout running and goes back to the Deck.
        element(app, "mode.title").tap()
        sleep(3)
        snap(app, "paused-deck")
        let resume = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Pick up")).firstMatch
        XCTAssertTrue(resume.waitForExistence(timeout: 10), "The Deck's foot picks the workout up")
        resume.tap()
        XCTAssertTrue(element(app, "mode.hold").waitForExistence(timeout: 10), "The workout came back")
        sleep(2)
        snap(app, "live2")
        element(app, "mode.hold").press(forDuration: 1.5)
        XCTAssertTrue(element(app, "mode.doneTotal").waitForExistence(timeout: 10), "Hold to finish finishes it")
        sleep(3)
        snap(app, "finished")
        // The first finished workout on a fresh simulator asks for Apple Health, over the Done page.
        for owner in [app, XCUIApplication(bundleIdentifier: "com.apple.HealthPrivacyService")] {
            let no = owner.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Don' AND label ENDSWITH 'Allow'"))
                .firstMatch
            if no.waitForExistence(timeout: 4) {
                no.tap()
                sleep(2)
                break
            }
        }
        // On Done the verb is Close.
        verb.tap()
        sleep(4)
        snap(app, "deck-after")
        XCTAssertFalse(resume.exists, "Nothing is left to pick up once it is finished")
    }

    private func element(_ app: XCUIApplication, _ id: String) -> XCUIElement {
        app.descendants(matching: .any)[id].firstMatch
    }

    private func snap(_ app: XCUIApplication, _ name: String) {
        guard let dir = ProcessInfo.processInfo.environment["UITEST_SNAPS"] else { return }
        try? app.screenshot().pngRepresentation.write(to: URL(fileURLWithPath: "\(dir)/\(name).png"))
        try? app.debugDescription.write(toFile: "\(dir)/\(name).txt", atomically: true, encoding: .utf8)
    }
}
