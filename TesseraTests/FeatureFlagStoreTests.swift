import Foundation
@testable import Tessera
import Testing

@MainActor
struct FeatureFlagStoreTests {
    private func fresh() -> UserDefaults {
        let name = "flags.test.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        defaults.removePersistentDomain(forName: name)
        return defaults
    }

    @Test func aFreshPhoneShipsEveryApprovedFeatureOn() {
        let defaults = fresh()
        #expect(FeatureFlagStore.isOn("homeMosaicMoods", defaults: defaults) == true)
        #expect(FeatureFlagStore.isOn("tasksApp", defaults: defaults) == true)
        #expect(FeatureFlagStore.isOn("homeAppsList", defaults: defaults) == true)
        #expect(FeatureFlagStore.isOn("calendar", defaults: defaults) == nil)
    }

    @Test func anOffHeAsksForStaysOffAndComesBack() {
        let defaults = fresh()
        FeatureFlagStore.set("twinsV2", on: false, defaults: defaults)
        #expect(FeatureFlagStore.isOn("twinsV2", defaults: defaults) == false)
        #expect(FeatureFlagStore.isOn("homeMosaicMoods", defaults: defaults) == true)
        FeatureFlagStore.set("twinsV2", on: true, defaults: defaults)
        #expect(FeatureFlagStore.isOn("twinsV2", defaults: defaults) == true)
        #expect(FeatureFlagStore.off(defaults: defaults).isEmpty)
    }

    @Test func aSwitchHeHadTurnedOffByHandStaysOffAfterTheFirstLaunch() {
        let defaults = fresh()
        defaults.set("Off", forKey: "review.restTimer")
        FeatureFlagStore.migrateOnce(defaults: defaults)
        #expect(FeatureFlagStore.isOn("restTimer", defaults: defaults) == false)
        #expect(FeatureFlagStore.isOn("homeMosaicMoods", defaults: defaults) == true)
        FeatureFlagStore.set("restTimer", on: true, defaults: defaults)
        FeatureFlagStore.migrateOnce(defaults: defaults)
        #expect(FeatureFlagStore.isOn("restTimer", defaults: defaults) == true)
    }

    @Test func theReviewChoicesFacadeReadsAndWritesTheSameStore() throws {
        let defaults = fresh()
        let choices = ReviewChoices(defaults: defaults, writes: true, usesFlags: true)
        let mosaic = try #require(ReviewChoices.all.first { $0.id == "homeMosaicMoods" })
        #expect(choices.value(of: mosaic) == "On")
        choices.set(mosaic, to: "Off")
        #expect(FeatureFlagStore.isOn("homeMosaicMoods", defaults: defaults) == false)
        #expect(choices.isTrying(mosaic))
        choices.resetAll([mosaic])
        #expect(choices.value(of: mosaic) == "On")
    }

    // MARK: The older Homes

    /// What the phone reads after an update from a build that stored `old`.
    private func updated(from old: String?) -> UserDefaults {
        let defaults = fresh()
        defaults.set(true, forKey: FeatureFlagStore.migratedKey)
        defaults.set("On", forKey: "review.homeV2")
        if let old {
            defaults.set(old, forKey: FeatureFlagStore.offKey)
        }
        FeatureFlagStore.retireOldHomes(defaults: defaults)
        FeatureFlagStore.migrateOnce(defaults: defaults)
        return defaults
    }

    private func bridgeIsAsShipped(_ defaults: UserDefaults) -> Bool {
        let choices = ReviewChoices(defaults: defaults, writes: true, usesFlags: true)
        return ["homeMosaicMoods", "homeMosaicMoments"].allSatisfy { choices.value(of: $0) == "On" }
    }

    @Test func aPhoneThatChoseHomeV2OpensOnBridgeAsItShips() {
        let defaults = updated(from: "homeMosaic;homeMosaicMoments;homeMosaicMoods;restTimer")
        #expect(bridgeIsAsShipped(defaults))
        #expect(defaults.string(forKey: FeatureFlagStore.offKey) == "restTimer", "his other choice stays")
        #expect(defaults.string(forKey: "review.homeV2") == nil)
    }

    @Test func aPhoneWithBothHomeSwitchesOffOpensOnBridgeAsItShips() {
        for old in ["homeMosaic;homeV2", "homeMosaic;homeMosaicMoods;homeV2"] {
            let defaults = updated(from: old)
            #expect(bridgeIsAsShipped(defaults), "\(old)")
            #expect(FeatureFlagStore.off(defaults: defaults).isEmpty, "\(old)")
        }
    }

    @Test func aPhoneAlreadyOnBridgeKeepsWhatHeTurnedOff() {
        let defaults = updated(from: "homeMosaicMoments;homeV2")
        #expect(FeatureFlagStore.off(defaults: defaults) == ["homeMosaicMoments"])
        FeatureFlagStore.retireOldHomes(defaults: defaults)
        #expect(FeatureFlagStore.off(defaults: defaults) == ["homeMosaicMoments"], "a second run changes nothing")
        #expect(bridgeIsAsShipped(updated(from: nil)))
    }
}
