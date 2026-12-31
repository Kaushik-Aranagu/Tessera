import SwiftUI
import TesseraCore

/// "How long do you have" (sheet 429): what Home's one thing shows while and after he slides on it.
extension BridgeStage {
    /// How long the time stays the big word after his finger has lifted.
    static let slideStays = Duration.milliseconds(650)

    /// What fits the time he said, in place of the ranked things.
    var freeThing: HomeThing? {
        freeStep.flatMap { free.indices.contains($0) ? HomeThing(free[$0], sliding: freeSlide) : nil }
    }

    /// His finger went `travel` points from where it came down; up is more time. One light tick a step.
    func slideFree(_ travel: CGFloat) {
        slideRests?.cancel()
        let from = slideFrom ?? freeStep ?? TimeSlide.start
        if slideFrom == nil {
            slideFrom = from
            HintStore.shared.hold()
        }
        say(TimeSlide.index(from: from, travel: travel))
    }

    func slideFreeEnded() {
        guard slideFrom != nil else { return }
        slideFrom = nil
        HintStore.shared.lifted(.bridgeTime)
        slideRests = Task { @MainActor in
            if !reduceMotion {
                try? await Task.sleep(for: Self.slideStays)
            }
            guard !Task.isCancelled else { return }
            withTesseraAnimation(.linear(duration: 0.01), reduceMotion: reduceMotion) { freeSlide = nil }
        }
    }

    /// One step without a finger. The thing shows at once: VoiceOver reads the time in its header.
    func stepFree(_ by: Int) {
        slideRests?.cancel()
        let from = freeStep.map { $0 + by } ?? TimeSlide.start
        say(min(max(from, 0), FreeTime.steps.count - 1), showsTime: false)
        if let spoken = freeThing?.spoken {
            AccessibilityNotification.Announcement(spoken).post()
        }
    }

    /// He said it ("I have 20 minutes"): the longest step inside it.
    func hasFree(minutes: Int) {
        slideRests?.cancel()
        say(FreeTime.step(for: minutes), showsTime: false)
    }

    private func say(_ step: Int, showsTime: Bool = true) {
        guard let model, step != freeStep || (freeSlide != nil) != showsTime else { return }
        if freeStep == nil {
            // The hours above were showing their own thing.
            faces.evening.goBack()
            let read = facts ?? MosaicFacts.make(engine: model.engine, now: AppClock.now)
            free = OneThings.freeTime(engine: model.engine, facts: read, plan: model.plan)
        }
        if showsTime, freeStep != nil || slideFrom != nil {
            tickBeats += 1
        }
        withTesseraAnimation(.linear(duration: 0.01), reduceMotion: reduceMotion) {
            freeSlide = showsTime ? (step < (freeStep ?? TimeSlide.start) ? .less : .more) : nil
            freeStep = step
        }
    }

    func forgetFree() {
        slideRests?.cancel()
        slideFrom = nil
        (freeStep, freeSlide, free) = (nil, nil, [])
    }
}
