import XCTest

/// The live forecast on the simulator (`-liveWeather`): run by hand with LIVE_WEATHER=1, a location set and location
/// allowed, because it needs the network. The caption must stop saying "Sample sky" on every page, even when the
/// forecast lands while the page is still opening.
@MainActor
final class LookoutLiveUITests: SimulatorOnlyTestCase {
    func testEveryPageTakesTheForecastThatLandsWhileItOpens() throws {
        let environment = ProcessInfo.processInfo.environment
        try XCTSkipUnless(environment["LIVE_WEATHER"] == "1", "Needs the network and a set location")
        for door in ["hours", "tonight", "week", "air", "sky"] {
            let app = XCUIApplication()
            app.launchArguments = ["-shellRoom", "lookout", "-shellProbe", "-liveWeather", "-shellDoor", door]
            app.launch()
            XCTAssertTrue(app.descendants(matching: .any)["shell.doorTitle"].waitForExistence(timeout: 60), door)
            let sample = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Sample sky'")).firstMatch
            XCTAssertTrue(sample.waitForNonExistence(timeout: 30), "\(door) still shows the sample")
            sleep(3)
            XCTAssertFalse(sample.exists, "\(door) went back to the sample")
            if let folder = environment["STILLS_DIR"] {
                try app.screenshot().pngRepresentation
                    .write(to: URL(fileURLWithPath: folder).appendingPathComponent("live-\(door).png"))
            }
        }
    }
}
