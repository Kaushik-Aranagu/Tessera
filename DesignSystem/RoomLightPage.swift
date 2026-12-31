import SwiftUI
import TesseraCore
import UIKit

/// The page of a room in the lake's light: three colors from the top down, and over the top a wide soft light in the
/// room's second color that drifts from one side to the other.
struct RoomLightPage: View {
    let half: RoomLight.Half
    let isDark: Bool
    let isKitchen: Bool

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        LinearGradient(
            stops: zip(half.page, RoomLight.stops).map { .init(color: Color(hex: $0), location: $1) },
            startPoint: .top, endPoint: .bottom
        )
        .overlay(alignment: .top) {
            DriftingLight(color: glow.color, strength: glow.strength, still: reduceMotion)
                .frame(height: 340)
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private var glow: (color: UInt32, strength: Double) {
        Self.glow(half, isDark: isDark, isKitchen: isKitchen)
    }

    /// The light's color and how much of it lies on the page at its middle. The Galley's is a pale yellow, which lifts
    /// the page. The others are only as strong as the small words over them allow.
    static func glow(_ half: RoomLight.Half, isDark: Bool, isKitchen: Bool) -> (color: UInt32, strength: Double) {
        if isKitchen {
            return isDark ? (0x7D6812, 0.3) : (0xFFF9D6, 0.75)
        }
        return (half.second, isDark ? 0.12 : 0.1)
    }
}

/// The soft light, moved by Core Animation, so the app draws nothing while it drifts. It stands still with
/// Reduce Motion and in Low Power Mode.
private struct DriftingLight: UIViewRepresentable {
    let color: UInt32
    let strength: Double
    let still: Bool

    func makeUIView(context _: Context) -> LightView {
        LightView()
    }

    func updateUIView(_ view: LightView, context _: Context) {
        view.show(color, strength: strength, still: still)
    }

    final class LightView: UIView {
        private static let size = CGSize(width: 640, height: 460)
        private static let seconds = 26.0
        /// How far to each side it goes.
        private static let reach = 70.0
        private static let drift = "drift"

        private let light = CAGradientLayer()
        private var still = false

        override init(frame: CGRect) {
            super.init(frame: frame)
            isUserInteractionEnabled = false
            light.type = .radial
            light.startPoint = CGPoint(x: 0.5, y: 0.5)
            light.endPoint = CGPoint(x: 1, y: 1)
            light.bounds = CGRect(origin: .zero, size: Self.size)
            layer.addSublayer(light)
            NotificationCenter.default.addObserver(self, selector: #selector(powerChanged),
                                                   name: .NSProcessInfoPowerStateDidChange, object: nil)
        }

        @available(*, unavailable)
        required init?(coder _: NSCoder) {
            fatalError("Not used")
        }

        func show(_ hex: UInt32, strength: Double, still: Bool) {
            let color = UIColor(red: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255,
                                blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            light.colors = [strength, strength * 0.55, 0].map { color.withAlphaComponent($0).cgColor }
            light.locations = [0, 0.45, 1]
            CATransaction.commit()
            self.still = still
            move()
        }

        override func layoutSubviews() {
            super.layoutSubviews()
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            light.position = CGPoint(x: bounds.midX, y: 40)
            CATransaction.commit()
        }

        override func didMoveToWindow() {
            super.didMoveToWindow()
            move()
        }

        /// Low Power Mode is told on any thread.
        @objc private nonisolated func powerChanged() {
            Task { @MainActor [weak self] in self?.move() }
        }

        private func move() {
            guard window != nil, !still, !ProcessInfo.processInfo.isLowPowerModeEnabled else {
                light.removeAnimation(forKey: Self.drift)
                return
            }
            guard light.animation(forKey: Self.drift) == nil else { return }
            let drift = CABasicAnimation(keyPath: "transform.translation.x")
            drift.fromValue = -Self.reach
            drift.toValue = Self.reach
            drift.duration = Self.seconds
            drift.autoreverses = true
            drift.repeatCount = .infinity
            drift.isRemovedOnCompletion = false
            drift.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            // It moves about 5 points a second: a low rate looks the same and lets the display rest.
            drift.preferredFrameRateRange = CAFrameRateRange(minimum: 8, maximum: 20, preferred: 15)
            light.add(drift, forKey: Self.drift)
        }
    }
}
