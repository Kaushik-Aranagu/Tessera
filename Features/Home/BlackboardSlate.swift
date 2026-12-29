import SwiftUI

/// The slate: uneven darkness from three octaves of value noise, fine grain, a soft light from the top-left, seven
/// faint ghosts of wiped chalk, and an edge that dissolves into the page as chalk dust.
///
/// It is a still picture, painted once off the main thread and kept. Drawing its tens of thousands of cells as the
/// Deck or a workout opened is what stopped the page halfway.
struct BlackboardSlate: View {
    let dark: Bool

    @Environment(\.displayScale) private var displayScale
    @State private var painted: CGImage?

    var body: some View {
        GeometryReader { proxy in
            let key = SlateKey(size: proxy.size, scale: displayScale, dark: dark)
            let picture = SlateStore.shared.kept(key) ?? painted
            ZStack {
                if let picture {
                    Image(decorative: picture, scale: displayScale)
                        .resizable()
                        .transition(.opacity)
                }
            }
            .frame(width: proxy.size.width, height: proxy.size.height)
            .task(id: key) {
                guard SlateStore.shared.kept(key) == nil else { return }
                let made = await SlateStore.shared.paint(key)
                guard !Task.isCancelled else { return }
                withTesseraAnimation(.easeOut(duration: 0.15), reduceMotion: false) { painted = made }
            }
        }
        .accessibilityHidden(true)
    }
}

struct SlateKey: Hashable, Sendable {
    var width: Int
    var height: Int
    var scale: Int
    var dark: Bool

    init(size: CGSize, scale: CGFloat, dark: Bool) {
        width = Int(size.width.rounded())
        height = Int(size.height.rounded())
        self.scale = max(1, Int(scale.rounded()))
        self.dark = dark
    }
}

/// The few slates in use (the Deck's by day and by night, the workout's), each painted once.
@MainActor
final class SlateStore {
    static let shared = SlateStore()
    static let most = 4

    private var pictures: [SlateKey: CGImage] = [:]
    private var order: [SlateKey] = []
    private var painting: [SlateKey: Task<CGImage?, Never>] = [:]

    func kept(_ key: SlateKey) -> CGImage? {
        pictures[key]
    }

    func paint(_ key: SlateKey) async -> CGImage? {
        if let picture = pictures[key] {
            return picture
        }
        let task = painting[key] ?? Task.detached(priority: .userInitiated) { SlatePainter.paint(key) }
        painting[key] = task
        let picture = await task.value
        painting[key] = nil
        if pictures[key] == nil, let picture {
            pictures[key] = picture
            order.append(key)
            if order.count > Self.most {
                pictures[order.removeFirst()] = nil
            }
        }
        return picture
    }
}

extension SlateStore {
    /// Paints the slates he is about to see while Home is still: the Deck's, then the workout's whole screen.
    func warm(dark: Bool) async {
        guard let window = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene })
            .flatMap(\.windows).first else { return }
        let scale = window.traitCollection.displayScale
        _ = await paint(SlateKey(size: LandingPlace.keystone.frame.size, scale: scale, dark: dark))
        guard !Task.isCancelled else { return }
        _ = await paint(SlateKey(size: window.bounds.size, scale: scale, dark: true))
    }
}

/// Paints a slate into a picture. Pure, so it can run on any thread.
enum SlatePainter {
    static func paint(_ key: SlateKey) -> CGImage? {
        guard key.width > 0, key.height > 0, let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(data: nil, width: key.width * key.scale, height: key.height * key.scale,
                                      bitsPerComponent: 8, bytesPerRow: 0, space: space,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return nil }
        // Top-left origin, in points, as the page draws.
        context.translateBy(x: 0, y: CGFloat(key.height * key.scale))
        context.scaleBy(x: CGFloat(key.scale), y: -CGFloat(key.scale))
        let size = CGSize(width: key.width, height: key.height)
        cells(in: context, size: size, dark: key.dark)
        var rng = ChalkRandom(seed: 91)
        ghosts(in: context, size: size, space: space, rng: &rng)
        grains(in: context, size: size, rng: &rng)
        return context.makeImage()
    }

    private static func cells(in context: CGContext, size: CGSize, dark: Bool) {
        let base: (red: CGFloat, green: CGFloat, blue: CGFloat) = dark ? (0.17, 0.19, 0.19) : (0.17, 0.21, 0.20)
        let cell: CGFloat = 1.5
        let feather: CGFloat = 44
        let featherY: CGFloat = 24
        for row in 0 ..< Int(ceil(size.height / cell)) {
            for column in 0 ..< Int(ceil(size.width / cell)) {
                let x = CGFloat(column) * cell
                let y = CGFloat(row) * cell
                // The dust edge: distance to the nearest edge, roughened by its own noise, eased over the feather. The
                // sides dissolve over the full 44 pt; top and bottom over 24 pt, so the writing keeps solid slate.
                let edge = min(min(x, size.width - x), min(y, size.height - y) * feather / featherY)
                var alpha: CGFloat = 1
                // Past this the roughening can't reach the feather, so its noise isn't worked out.
                if edge < feather * 1.45 {
                    let ragged = edge + (BoardNoise.fractal(x / 14, y / 14, seed: 11) - 0.5) * feather * 0.9
                    let reach = max(0, min(1, ragged / feather))
                    let eased = reach * reach * (3 - 2 * reach)
                    // Dither the feather: inside it each cell keeps or drops by fine noise, so the edge breaks into
                    // grains of dust instead of a soft gradient or visible cells.
                    let hashed = (column &* 73_856_093) ^ (row &* 19_349_663) ^ 0x5BD1_E995
                    let grain = CGFloat(abs(hashed) % 1000) / 1000
                    alpha = eased >= 0.98 ? 1 : (grain < eased ? min(1, eased * 1.3) : eased * 0.25)
                }
                guard alpha > 0.01 else { continue }
                let shade = BoardNoise.fractal(x / 60, y / 60, seed: 3)
                let light = 0.05 * (1 - (x / size.width + y / size.height) / 2)
                let tone = (shade - 0.5) * 0.06 + light
                context.setFillColor(red: base.red + tone, green: base.green + tone, blue: base.blue + tone,
                                     alpha: alpha)
                context.fill(CGRect(x: x, y: y, width: cell + 0.5, height: cell + 0.5))
            }
        }
    }

    /// Ghosts of wiped chalk: wide soft smears.
    private static func ghosts(in context: CGContext, size: CGSize, space: CGColorSpace, rng: inout ChalkRandom) {
        let smear = CGGradient(colorSpace: space, colorComponents: [1, 1, 1, 0.05, 1, 1, 1, 0], locations: [0, 1],
                               count: 2)
        for _ in 0 ..< 7 {
            let width = 70 + rng.next() * 120
            let height = 14 + rng.next() * 26
            let rect = CGRect(x: rng.next() * (size.width - width), y: 30 + rng.next() * (size.height - 60),
                              width: width, height: height)
            guard let smear else { continue }
            let centre = CGPoint(x: rect.midX, y: rect.midY)
            context.saveGState()
            context.addEllipse(in: rect)
            context.clip()
            context.drawRadialGradient(smear, startCenter: centre, startRadius: 0, endCenter: centre,
                                       endRadius: width / 2, options: [])
            context.restoreGState()
        }
    }

    private static func grains(in context: CGContext, size: CGSize, rng: inout ChalkRandom) {
        let feather: CGFloat = 44
        // Loose dust along the edge, some settled on the page.
        for _ in 0 ..< 160 {
            let alongTop = rng.next() < 0.5
            let x = rng.next() * size.width
            let depth = rng.next() * feather * 0.8
            let y = alongTop ? depth : size.height - depth
            let side = 0.6 + rng.next() * 1.1
            context.setFillColor(red: 0xF1 / 255, green: 0xEE / 255, blue: 0xE6 / 255, alpha: 0.12 + rng.next() * 0.2)
            context.fillEllipse(in: CGRect(x: x, y: y, width: side, height: side))
        }
        // Fine grain over the solid slate.
        context.setFillColor(red: 1, green: 1, blue: 1, alpha: 0.04)
        for _ in 0 ..< 700 {
            let point = CGPoint(x: rng.next() * size.width, y: feather * 0.5 + rng.next() * (size.height - feather))
            context.fill(CGRect(origin: point, size: CGSize(width: 0.8, height: 0.8)))
        }
    }
}
