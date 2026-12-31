import SwiftUI
import TesseraCore

/// What the mosaic's faces draw, and the thing an hour of the evening is about.
extension BridgeStage {
    /// Home 236: what the faces draw this minute. The weather is the Lookout's live forecast, sample when there is
    /// none;
    /// the workout is only whether one is going, its length and its rest; Now is the board's own latest line.
    func updateFaces(backdrop: MosaicBackdrop, read: MosaicFacts, at now: Date) {
        guard let model else { return }
        let phase = MosaicScenePicker.phase(read)
        let pick = MosaicScenePicker.pick(backdrop, facts: read, place: nil, weather: nil)
        gallery = MosaicGallery.sequence(backdrop: backdrop, pick: pick, phase: phase)
        let night = LookoutNight(LiveWeather.shared.snapshot(now: read.now))
        let isMadeUp = LiveWeather.shared.current(now: read.now) == nil && !SampleData.isOn
        let workout = model.session.flatMap { session -> MosaicWorkoutReading? in
            guard session.finishedAt == nil else { return nil }
            return MosaicWorkoutReading(startedAt: session.startedAt, restEndsAt: session.restEndsAt,
                                        restTotal: session.restTotal)
        }
        faces.update(
            // A sample's rain is drawn only over sample days: over his own it would read as a fact.
            MosaicFaceInputs(evening: EveningFacts(now: read.now, sunrise: read.sunrise, sunset: read.sunset,
                                                   things: ahead.compactMap { thing in
                                                       thing.startsAt.map { (thing.id, $0) }
                                                   }, night: isMadeUp ? nil : night),
                             scenery: gallery.first, announcement: announcement,
                             weather: LiveWeather.shared.mosaic(now: now), workout: workout),
            sequence: gallery, on: { MosaicFaceStack.isOn($0) }, now: now
        )
    }

    /// The next rain or snow and its hour, from the same forecast as the weather face; nil while it already falls, and
    /// a sample's rain is never said over his own days.
    static func rainAhead(now: Date) -> (word: String, from: Date)? {
        let isMadeUp = LiveWeather.shared.current(now: now) == nil && !SampleData.isOn
        let sky = LiveWeather.shared.snapshot(now: now)
        func falls(_ kind: WeatherKind) -> Bool {
            WeatherWords.isWet(kind) || [.snow, .heavySnow, .snowGrains].contains(kind)
        }
        guard !isMadeUp, !falls(sky.kind), let hour = sky.hours.first(where: { $0.date > now && falls($0.kind) })
        else { return nil }
        return (WeatherWords.short(hour.kind, night: false), hour.date)
    }

    /// The thing at the hour he is looking at, while he looks (sheet 407).
    var hourThing: HomeThing? {
        guard faces.current?.kind == .evening, let id = faces.evening.thing else { return nil }
        return ahead.first { $0.id == id }
    }
}
