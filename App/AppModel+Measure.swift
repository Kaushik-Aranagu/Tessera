import Foundation
import TesseraCore
import TesseraTess

/// The unit wheel's two services (Design sheet 115): his unit pick per kind, and the exchange rates the money wheel
/// uses. Both are display only: a stored value never changes when a unit does.
extension AppModel {
    /// The unit he last picked for each kind (nothing picked yet: each measure keeps its own unit).
    var displayUnits: DisplayUnits {
        _ = revision
        return settingsAreReal ? SettingsStore(engine: engine).read().displayUnits : DisplayUnits()
    }

    /// He swiped a unit: remember it for the whole kind, so every weight (or length, or time...) changes with it.
    func chooseUnit(_ unit: String, for kind: MeasureKind) {
        updateSettings { $0.displayUnits.choose(unit, for: kind) }
    }

    /// The only fetch instance in the app. Its once-an-hour cap is per instance, so it must stay one.
    var currencyFetch: CurrencyRatesFetch {
        if let fetch = currencyFetchStore {
            return fetch
        }
        let fetch = CurrencyRatesFetch()
        currencyFetchStore = fetch
        return fetch
    }

    /// THE call site of the rates fetch. A page that shows money calls this once when it opens (`.refreshesRates()`
    /// below, applied to the page, never to a row or a view that redraws); `refreshIfNeeded()` itself answers with the
    /// saved table at once unless one is due (nothing saved, or the last try was over an hour ago), so a second page
    /// opening inside the hour makes no request. Only the public ECB file is asked for; nothing of his goes with it.
    @discardableResult
    func refreshRates() async -> CurrencyRates? {
        let table = await currencyFetch.refreshIfNeeded()
        if table != ratesTable {
            ratesTable = table
        }
        return table
    }
}

extension AppModel {
    /// Puts the settings with no store to read in force (quiet hours, the hour the day turns over, the unit of
    /// weights): at launch and after a change. Off on a throwaway store.
    func applySettingsProcessWide() {
        guard settingsAreReal else { return }
        let settings = SettingsStore(engine: engine).read()
        settings.applyProcessWide()
        Self.showWeights(in: settings.displayUnits.massUnit ?? .kilograms)
    }

    /// The unit weights are shown in and the one Tess hears a bare number in, always together: apart, "80" said to a
    /// board in pounds would be saved as 80 kg.
    static func showWeights(in unit: MassUnit) {
        Format.unit = unit
        TessUnits.weight = unit
    }

    /// Every write to the settings that the process-wide ones read (quiet hours, the hour the day turns over, the
    /// unit of weights) goes through here, so they are in force at once.
    func updateSettings(_ change: (inout TesseraSettings) -> Void) {
        guard settingsAreReal else { return }
        _ = try? SettingsStore(engine: engine).update(change)
        applySettingsProcessWide()
        touch()
    }

    /// "Everything as before" for the mosaic: Tess picks again, beside the Review switches' own reset.
    func resetMosaicSetting() {
        guard settingsAreReal else { return }
        _ = try? SettingsStore(engine: engine).resetMosaic()
        applySettingsProcessWide()
        touch()
    }
}
