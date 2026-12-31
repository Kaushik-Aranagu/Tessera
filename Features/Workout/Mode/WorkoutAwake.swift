import SwiftUI
import UIKit

extension WorkoutSession {
    /// While he trains the screen stays on: through a rest too, and up to 45 minutes after the last thing he did (as
    /// on the cook page), so a workout left open doesn't keep the phone lit all night. A finished one lets it sleep.
    func keepsAwake(at now: Date) -> Bool {
        finishedAt == nil && now.timeIntervalSince(lastTouchedAt) < 45 * 60
    }
}

/// Keeps the phone from locking while the full-screen workout is open, and hands it back when that closes.
struct WorkoutAwake: ViewModifier {
    let session: WorkoutSession?
    @Environment(\.scenePhase) private var scenePhase

    func body(content: Content) -> some View {
        content
            .onAppear { refresh() }
            .onChange(of: scenePhase) { refresh() }
            .onChange(of: session?.lastTouchedAt) { refresh() }
            .onChange(of: session?.finishedAt) { refresh() }
            .onDisappear { UIApplication.shared.isIdleTimerDisabled = false }
            .task {
                while !Task.isCancelled {
                    try? await Task.sleep(for: .seconds(20))
                    guard !Task.isCancelled else { return }
                    refresh()
                }
            }
    }

    private func refresh() {
        UIApplication.shared.isIdleTimerDisabled = scenePhase == .active
            && session?.keepsAwake(at: AppClock.now) == true
    }
}
