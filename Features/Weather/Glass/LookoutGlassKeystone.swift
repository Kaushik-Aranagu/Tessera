import SwiftUI
import UIKit

extension LookoutGlass {
    func draw(_ context: inout GraphicsContext, look: KeystoneLook) {
        LookoutGlassArt(glass: self, look: look).draw(&context)
    }
}

/// The Lookout's centerpiece in the keystone slot (sheet 407): no panel, only the night on the sky itself.
struct LookoutGlassKeystone: View {
    let glass: LookoutGlass
    let night: LookoutNight
    /// The hour whose page is open, by its place on the glass.
    var focus: Int?

    var body: some View {
        KeystoneStage(piece: glass, feature: LiveFeatures.lookoutSky, accent: WeatherAccent.room,
                      bleed: EdgeInsets(top: 6, leading: LookoutGlassArt.reach, bottom: 6,
                                        trailing: LookoutGlassArt.reach))
            .overlay { LookoutGlassSpoken(glass: glass) }
            .onChange(of: Shown(night: night, focus: focus), initial: true) { _, now in
                glass.show(now.night, focus: now.focus)
            }
    }

    private struct Shown: Equatable {
        var night: LookoutNight
        var focus: Int?
    }
}

/// The night in VoiceOver: one element that goes on or back an hour. It never takes a touch.
private struct LookoutGlassSpoken: View {
    let glass: LookoutGlass

    var body: some View {
        Color.clear
            .accessibilityElement()
            .accessibilityLabel("The hours ahead")
            .accessibilityValue(glass.night.spoken(glass.index, calendar: glass.calendar))
            .accessibilityHint("Opens the hours")
            .accessibilityAddTraits(.isButton)
            .accessibilityIdentifier("weather.condition")
            .accessibilityAdjustableAction { direction in
                switch direction {
                case .increment: glass.turn(by: 1)
                case .decrement: glass.turn(by: -1)
                @unknown default: break
                }
            }
            .accessibilityAction { glass.open?() }
            .accessibilityHidden(glass.night.points.isEmpty)
            .allowsHitTesting(false)
    }
}

/// The beads, drawn once each when the first rain comes: dark at the top, bright at the foot, as a drop turns the sky
/// upside down, with one catch of light.
@MainActor
enum LookoutBeadImages {
    static let margin = 2.0

    static let all: [Image] = LookoutBead.radii.map { Image(uiImage: make($0)) }

    private static func make(_ radius: Double) -> UIImage {
        let side = 2 * (radius + margin)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 3
        format.opaque = false
        return UIGraphicsImageRenderer(size: CGSize(width: side, height: side), format: format).image { renderer in
            let context = renderer.cgContext
            let drop = CGRect(x: margin + radius * 0.06, y: margin, width: radius * 1.88, height: radius * 2)
            let colors = [UIColor(red: 0.02, green: 0.04, blue: 0.11, alpha: 0.6), UIColor(white: 1, alpha: 0.06),
                          UIColor(white: 1, alpha: 0.62)].map(\.cgColor) as CFArray
            guard let fill = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors,
                                        locations: [0, 0.55, 1]) else { return }
            context.saveGState()
            context.addEllipse(in: drop)
            context.clip()
            context.drawLinearGradient(fill, start: CGPoint(x: side / 2, y: margin),
                                       end: CGPoint(x: side / 2, y: side - margin), options: [])
            context.restoreGState()
            context.translateBy(x: side / 2 - radius * 0.32, y: side / 2 - radius * 0.42)
            context.rotate(by: -0.6)
            context.setFillColor(UIColor(white: 1, alpha: 0.95).cgColor)
            context.fillEllipse(in: CGRect(x: -radius * 0.2, y: -radius * 0.14, width: radius * 0.4,
                                           height: radius * 0.28))
        }
    }
}

/// The page behind the Lookout: the hour's own sky photograph, with the next hour's fading in over it as his finger
/// moves. The photographs are graded ahead of time (`LookoutPlateStore`), so a fade is two flat images and nothing
/// else.
struct LookoutNightSky: View {
    let glass: LookoutGlass
    /// One for each of the glass's hours.
    let plates: [LookoutPlate]
    /// The drawn sky, for a photograph that is missing.
    let fallback: AnyView

    private let store = LookoutPlateStore.shared

    /// The sky changing by the clock, with no finger on it.
    private static let fade: Animation = .easeInOut(duration: 8)

    private struct Layer: Identifiable {
        let plate: LookoutPlate
        let opacity: Double
        var id: LookoutPlate {
            plate
        }
    }

    private var layers: [Layer] {
        let sky = glass.sky
        guard let under = plates.indices.contains(sky.under) ? plates[sky.under] : plates.first else { return [] }
        guard plates.indices.contains(sky.over), plates[sky.over] != under, sky.amount > 0 else {
            return [Layer(plate: under, opacity: 1)]
        }
        return [Layer(plate: under, opacity: 1), Layer(plate: plates[sky.over], opacity: sky.amount)]
    }

    var body: some View {
        ZStack {
            fallback
            ForEach(layers) { layer in
                if let image = store.image(layer.plate) {
                    Color.clear
                        .overlay { Image(uiImage: image).resizable().aspectRatio(contentMode: .fill) }
                        .clipped()
                        .opacity(layer.opacity)
                        .transition(.opacity)
                }
            }
        }
        .tesseraAnimation(Self.fade, value: plates.first)
        .tesseraAnimation(.easeOut(duration: 0.25), value: plates.first.flatMap(store.image) != nil)
        .accessibilityHidden(true)
        .onChange(of: plates, initial: true) { _, now in store.prepare(now) }
    }
}
