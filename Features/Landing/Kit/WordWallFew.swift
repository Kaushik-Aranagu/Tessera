import CoreGraphics
import Foundation

/// The wall when the words are few (sheet 394, ported from the board's `packFew`): each title once, broken onto one to
/// three lines and sized so every row meets both edges, then single words only if the band still has room. Fillers come
/// from a note's areas first, then words of titles, then its first line, and open that note.
enum WordWallFew {
    /// The most words this packer takes; more than this and the plain rows fill the wall.
    static let most = 6

    private static let common: Set<String> = [
        "the", "and", "for", "with", "that", "this", "from", "have", "has", "was", "are", "but", "not", "you", "your",
        "its", "his", "her", "our", "can", "will", "all", "any", "too", "also", "then", "than", "into", "onto", "about",
        "some", "more", "very", "just", "when", "what", "which", "they", "them", "there", "here", "been", "being",
    ]

    private struct Brick {
        let id: String
        let lines: [String]
        /// Each line's width per point of font size.
        let widths: [CGFloat]
        let sum: CGFloat
        /// A filler's place among its note's title words, so two in a row are never side by side.
        var order: Int?
        var filler = false
    }

    private struct Row {
        var height: CGFloat
        var smallest: CGFloat
        var largest: CGFloat
        var bricks: [(brick: Brick, width: CGFloat)]
    }

    private struct Filler {
        var row: Row
        var mask: Int
    }

    private struct Best {
        var score: CGFloat
        var left: CGFloat
        var rows: [Row]
    }

    static func pack(words: [WallWord], size: CGSize, advance: (String) -> CGFloat) -> [WallBrick] {
        let count = words.count
        guard count > 0, count <= most, size.width > 0, size.height > 0 else { return [] }
        let gap = WordWallLayout.gap, floor = WordWallLayout.minimumSize
        let fillerRows = rows(of: fillers(words, advance: advance), size: size)
        var best: Best?
        for chosen in choices(words, advance: advance) {
            for cut in cuts(count) {
                var index = 0, built: [Row] = []
                for take in cut {
                    let next = row(Array(chosen[index ..< index + take]), width: size.width)
                    if next.smallest < floor {
                        break
                    }
                    built.append(next)
                    index += take
                }
                guard index == count else { continue }
                let used = built.reduce(0) { $0 + $1.height } + gap * CGFloat(built.count - 1)
                if used <= size.height {
                    fill(built, used: used, height: size.height, fillers: fillerRows, lone: count == 1, best: &best)
                }
            }
        }
        return best.map(place) ?? []
    }

    /// Scores these title rows bare, then with filler rows under them, keeping the fullest.
    private static func fill(_ built: [Row], used: CGFloat, height: CGFloat, fillers: [Filler], lone: Bool,
                             best: inout Best?)
    {
        let gap = WordWallLayout.gap
        let largest = built.map(\.largest).max() ?? 0
        // Rows of near the same height read as a grid.
        let even: CGFloat = Set(built.map { Int(($0.height / 9).rounded()) }).count < built.count ? 6 : 0
        func offer(_ extra: [Row]) {
            let left = height - used - extra.reduce(0) { $0 + $1.height + gap }
            // A filler is never bigger than the biggest title line.
            guard left >= 0, !extra.contains(where: { $0.largest > largest * 1.05 }) else { return }
            let score = left * 3 + CGFloat(extra.count) * 30 + (height - used) * 0.5 + even
            if score < best?.score ?? .greatestFiniteMagnitude {
                best = Best(score: score, left: left, rows: built + extra)
            }
        }
        offer([])
        let spare = height - used
        guard spare > 8 else { return }
        // The tallest filler row that still fits under what is there.
        func close(_ extra: [Row], mask: Int, need: CGFloat, cost: CGFloat) {
            guard need >= 10, spare * 0.5 + cost < best?.score ?? .greatestFiniteMagnitude else { return }
            var low = 0, high = fillers.count
            while low < high {
                let middle = (low + high) / 2
                if fillers[middle].row.height <= need {
                    low = middle + 1
                } else {
                    high = middle
                }
            }
            for at in stride(from: low - 1, through: max(0, low - 40), by: -1) {
                let filler = fillers[at]
                if mask & filler.mask == 0, filler.row.largest <= largest * 1.05 {
                    offer(extra + [filler.row])
                    break
                }
            }
        }
        close([], mask: 0, need: spare - gap, cost: 30)
        for filler in fillers {
            close([filler.row], mask: filler.mask, need: spare - filler.row.height - 2 * gap, cost: 60)
        }
        // A lone note may use three filler rows.
        if lone, best?.left ?? 0 > 8 {
            for first in stride(from: 0, to: fillers.count, by: max(1, fillers.count / 60)) {
                let one = fillers[first]
                for two in fillers where one.mask & two.mask == 0 {
                    close([one.row, two.row], mask: one.mask | two.mask,
                          need: spare - one.row.height - two.row.height - 3 * gap, cost: 90)
                }
            }
        }
    }

    private static func brick(_ id: String, _ lines: [String], advance: (String) -> CGFloat) -> Brick {
        // The room the board leaves for the heavier strokes of the wall.
        let widths = lines.map { max(advance($0) + 0.035, 0.05) }
        return Brick(id: id, lines: lines, widths: widths, sum: widths.reduce(0) { $0 + 1 / $1 })
    }

    /// Side by side at one height: each brick as wide as its stacked lines need to reach it.
    private static func row(_ bricks: [Brick], width: CGFloat) -> Row {
        let gap = WordWallLayout.gap, cap = WordWallLayout.capRatio
        let inverse = bricks.reduce(0) { $0 + 1 / (cap * $1.sum) }
        let gaps = bricks.reduce(0) { $0 + CGFloat($1.lines.count - 1) * gap / (cap * $1.sum) }
        let height = (width - gap * CGFloat(bricks.count - 1) + gaps) / inverse
        var smallest = CGFloat.greatestFiniteMagnitude, largest: CGFloat = 0
        let sized = bricks.map { brick in
            let across = (height - CGFloat(brick.lines.count - 1) * gap) / (cap * brick.sum)
            for line in brick.widths {
                smallest = min(smallest, across / line)
                largest = max(largest, across / line)
            }
            return (brick: brick, width: across)
        }
        return Row(height: height, smallest: smallest, largest: largest, bricks: sized)
    }

    /// Every combination of the titles' line breaks, fewer breaks tried when there are many titles.
    private static func choices(_ words: [WallWord], advance: (String) -> CGFloat) -> [[Brick]] {
        let kept = words.count >= 6 ? 3 : words.count >= 4 ? 4 : 12
        var all: [[Brick]] = [[]]
        for word in words {
            let options = breaks(word.text).prefix(kept).map { brick(word.id, $0, advance: advance) }
            all = all.flatMap { chosen in options.map { chosen + [$0] } }
        }
        return all
    }

    private static func place(_ best: Best) -> [WallBrick] {
        let gap = WordWallLayout.gap, cap = WordWallLayout.capRatio
        // What is left is shared between the rows, never by stretching a letter; one row sits in the middle.
        let extra = best.rows.count > 1 ? best.left / CGFloat(best.rows.count - 1) : 0
        var y: CGFloat = best.rows.count > 1 ? 0 : best.left / 2
        var placed: [WallBrick] = []
        var index = 0
        for row in best.rows {
            var x: CGFloat = 0
            for (brick, across) in row.bricks {
                var top = y
                for (line, text) in brick.lines.enumerated() {
                    let font = across / brick.widths[line]
                    placed.append(WallBrick(id: "\(brick.id)#\(index).\(line)", wordID: brick.id, text: text,
                                            frame: CGRect(x: x, y: top, width: across, height: font * cap),
                                            fontSize: font, colorIndex: WordWallLayout.colorIndex(index),
                                            isHidden: brick.filler || line > 0))
                    top += font * cap + gap
                }
                x += across + gap
                index += 1
            }
            y += row.height + gap + extra
        }
        return placed
    }

    /// Every way to set a title on one, two or three lines, broken at spaces; the whole title first.
    static func breaks(_ title: String) -> [[String]] {
        let words = title.split(separator: " ").map(String.init)
        var all = [[title]]
        func join(_ range: Range<Int>) -> String {
            words[range].joined(separator: " ")
        }
        guard words.count > 1 else { return all }
        for first in 1 ..< words.count {
            all.append([join(0 ..< first), join(first ..< words.count)])
            for second in (first + 1) ..< max(words.count, first + 1) {
                all.append([join(0 ..< first), join(first ..< second), join(second ..< words.count)])
            }
        }
        return all
    }

    /// The ways to share `count` bricks into rows of at most three, in order.
    static func cuts(_ count: Int) -> [[Int]] {
        guard count > 0 else { return [[]] }
        return (1 ... min(3, count)).flatMap { take in cuts(count - take).map { [take] + $0 } }
    }

    private static func fillers(_ words: [WallWord], advance: (String) -> CGFloat) -> [Brick] {
        let titles = Set(words.map { $0.text.lowercased() })
        var seen = Set<String>()
        var found: [Brick] = []
        func put(_ text: String, _ id: String, order: Int? = nil) {
            let key = text.lowercased()
            guard key.count >= 3, !common.contains(key), !titles.contains(key),
                  seen.insert(key).inserted else { return }
            var filler = brick(id, [text], advance: advance)
            filler.order = order
            filler.filler = true
            found.append(filler)
        }
        for word in words {
            word.areas.forEach { put($0, word.id) }
        }
        for word in words {
            let parts = word.text.split(separator: " ")
            if parts.count > 1 {
                for (order, part) in parts.enumerated() {
                    put(part.filter { $0.isLetter || $0.isNumber }, word.id, order: order)
                }
            }
        }
        if found.count < 6 {
            for word in words {
                let first = word.firstLine.split(whereSeparator: { !$0.isLetter && !$0.isNumber }).prefix(14)
                for part in first where part.count > 3 {
                    put(String(part), word.id)
                }
            }
        }
        return Array(found.prefix(12))
    }

    /// Every row of two to five fillers that fits, shortest first.
    private static func rows(of fillers: [Brick], size: CGSize) -> [Filler] {
        var all: [Filler] = []
        for mask in 0 ..< 1 << fillers.count {
            let chosen = fillers.indices.filter { mask >> $0 & 1 == 1 }.map { fillers[$0] }
            guard (2 ... 5).contains(chosen.count) else { continue }
            let neighbours = zip(chosen, chosen.dropFirst()).contains { left, right in
                left.id == right.id && right.order != nil && left.order.map { $0 + 1 } == right.order
            }
            guard !neighbours else { continue }
            let built = row(chosen, width: size.width)
            if built.smallest >= WordWallLayout.minimumSize, built.height < size.height {
                all.append(Filler(row: built, mask: mask))
            }
        }
        return all.sorted { $0.row.height < $1.row.height }
    }
}
