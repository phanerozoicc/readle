import SwiftUI
import ReadleModel
import ReadleDesign

/// Lays items out like running text: left to right, breaking where the text may break, each line a fixed height.
///
/// An item bound to the one before it, such as a comma after a word, moves to the next line together with it. Spacing that
/// lands at the end of a line is placed with no width, so nothing reaches past the margin.
struct TokenFlow: Layout {
    let lineHeight: CGFloat
    let items: [ReaderItem]

    struct Placed {
        let index: Int
        let size: CGSize
        var x: CGFloat
        var hangs = false
    }

    struct Row {
        var items: [Placed] = []
        /// Index of the first item, so a glued group never drags the whole line along.
        var start = 0
        var width: CGFloat = 0
    }

    struct Cache {
        var width: CGFloat?
        var rows: [Row] = []
    }

    func makeCache(subviews: Subviews) -> Cache {
        Cache(width: nil, rows: [])
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout Cache) -> CGSize {
        let width = Self.usable(proposal.width)
        if width != cache.width {
            cache = arrange(width: width, subviews: subviews)
        }
        return CGSize(width: width ?? cache.rows.first?.width ?? 0, height: lineHeight * CGFloat(cache.rows.count))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout Cache) {
        let width = Self.usable(proposal.width)
        if width != cache.width {
            cache = arrange(width: width, subviews: subviews)
        }
        for (line, row) in cache.rows.enumerated() {
            let y = bounds.minY + CGFloat(line) * lineHeight
            for placed in row.items {
                subviews[placed.index].place(
                    at: CGPoint(x: bounds.minX + placed.x, y: y),
                    anchor: .topLeading,
                    proposal: ProposedViewSize(width: placed.hangs ? 0 : placed.size.width, height: lineHeight)
                )
            }
        }
    }

    private static func usable(_ width: CGFloat?) -> CGFloat? {
        guard let width, width.isFinite, width > 0 else { return nil }
        return width
    }

    private func arrange(width: CGFloat?, subviews: Subviews) -> Cache {
        let limit = width ?? .infinity
        var rows: [Row] = []
        for (index, subview) in subviews.enumerated() {
            let size = subview.sizeThatFits(.unspecified)
            var row = rows.popLast() ?? Row(start: index)

            if !row.items.isEmpty, row.width + size.width > limit {
                var breakAt = index
                while breakAt > row.start, items[breakAt].isBoundToLeft {
                    breakAt -= 1
                }
                if breakAt == row.start {
                    breakAt = index
                }
                let movedCount = row.items.count - (breakAt - row.start)
                var moved = Array(row.items.suffix(movedCount))
                row.items.removeLast(movedCount)
                if let last = row.items.last, items[last.index].isSpacing {
                    row.items[row.items.count - 1].hangs = true
                }
                row.width = row.items.last.map { $0.x + $0.size.width } ?? 0
                rows.append(row)

                var x: CGFloat = 0
                for position in moved.indices {
                    moved[position].x = x
                    x += moved[position].size.width
                }
                row = Row(items: moved, start: breakAt, width: x)
            }

            row.items.append(Placed(index: index, size: size, x: row.width))
            row.width += size.width
            rows.append(row)
        }
        return Cache(width: width, rows: rows)
    }
}
