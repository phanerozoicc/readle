import SwiftUI
import ReadleModel
import ReadleDesign

/// Lays out short pieces the way text lays out words: centered rows that wrap, first baselines aligned.
struct FlowLayout: Layout {
    /// Space between neighbours.
    var spacing: CGFloat
    /// Extra distance between rows.
    var lineSpacing: CGFloat

    struct Cache {
        var sizes: [CGSize] = []
        var baselines: [CGFloat] = []
    }

    /// One row of pieces, as wide as they are together.
    struct Row {
        let indices: Range<Int>
        let width: CGFloat
        /// From the top of the row to its lowest first baseline.
        let baseline: CGFloat
        /// From that baseline to the bottom of the row.
        let descent: CGFloat

        var height: CGFloat { baseline + descent }
    }

    func makeCache(subviews: Subviews) -> Cache {
        measure(subviews)
    }

    func updateCache(_ cache: inout Cache, subviews: Subviews) {
        cache = measure(subviews)
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout Cache) -> CGSize {
        let rows = Self.rows(sizes: cache.sizes, baselines: cache.baselines, maxWidth: wrapWidth(for: proposal), spacing: spacing)
        let width = rows.map(\.width).max() ?? 0
        let height = rows.reduce(0) { $0 + $1.height } + CGFloat(max(rows.count - 1, 0)) * lineSpacing
        return CGSize(width: width, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout Cache) {
        let rows = Self.rows(sizes: cache.sizes, baselines: cache.baselines, maxWidth: wrapWidth(for: proposal), spacing: spacing)
        var top = bounds.minY
        for row in rows {
            var left = bounds.midX - row.width / 2
            for index in row.indices {
                subviews[index].place(
                    at: CGPoint(x: left, y: top + row.baseline - cache.baselines[index]),
                    anchor: .topLeading,
                    proposal: ProposedViewSize(cache.sizes[index])
                )
                left += cache.sizes[index].width + spacing
            }
            top += row.height + lineSpacing
        }
    }

    private func measure(_ subviews: Subviews) -> Cache {
        var cache = Cache()
        for subview in subviews {
            cache.sizes.append(subview.sizeThatFits(.unspecified))
            cache.baselines.append(subview.dimensions(in: .unspecified)[VerticalAlignment.firstTextBaseline])
        }
        return cache
    }

    /// A positive finite width to wrap at. Anything else puts every piece on one row.
    private func wrapWidth(for proposal: ProposedViewSize) -> CGFloat {
        guard let width = proposal.width, width > 0, width.isFinite else { return .infinity }
        return width
    }

    /// Fills one row after another with pieces side by side. A row that fits exactly does not wrap.
    static func rows(sizes: [CGSize], baselines: [CGFloat], maxWidth: CGFloat, spacing: CGFloat) -> [Row] {
        var rows: [Row] = []
        var start = 0
        var width: CGFloat = 0
        var baseline: CGFloat = 0
        var descent: CGFloat = 0
        for index in sizes.indices {
            var added = (index > start ? spacing : 0) + sizes[index].width
            if index > start, width + added > maxWidth {
                rows.append(Row(indices: start..<index, width: width, baseline: baseline, descent: descent))
                start = index
                width = 0
                baseline = 0
                descent = 0
                added = sizes[index].width
            }
            width += added
            baseline = max(baseline, baselines[index])
            descent = max(descent, sizes[index].height - baselines[index])
        }
        if start < sizes.count {
            rows.append(Row(indices: start..<sizes.count, width: width, baseline: baseline, descent: descent))
        }
        return rows
    }
}
