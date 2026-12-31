import XCTest

/// The live forecast on the simulator (`-liveWeather`): run by hand with LIVE_WEATHER=1, a location set and location
/// allowed, because it needs the network. Every page must leave its empty sky, even when the forecast lands while the
/// page is still opening.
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
            let words = ["Sample sky", "Getting your sky", "No forecast yet", "Your sky needs a place"]
            let empty = app.staticTexts.matching(NSCompoundPredicate(orPredicateWithSubpredicates: words.map {
                NSPredicate(format: "label BEGINSWITH %@", $0)
            })).firstMatch
            XCTAssertTrue(empty.waitForNonExistence(timeout: 30), "\(door) still has no forecast")
            sleep(3)
            XCTAssertFalse(empty.exists, "\(door) went back to an empty sky")
            if let folder = environment["STILLS_DIR"] {
                try app.screenshot().pngRepresentation
                    .write(to: URL(fileURLWithPath: folder).appendingPathComponent("live-\(door).png"))
            }
        }
    }
}
