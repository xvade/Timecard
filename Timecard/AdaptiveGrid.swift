import SwiftUI

/// A grid of equal-width columns that lays out *every* child up front.
///
/// It replaces `LazyVGrid(.adaptive(minimum:))` for the timer grids. Those hold
/// at most a few dozen buttons, so laziness bought nothing — and a lazy grid
/// only builds the cells it believes are on screen, which is how a folder could
/// come up blank (see ``HomeView``). Here a child that exists is always placed.
///
/// As many columns as fit at `minimumColumnWidth` are used (at least one), each
/// stretched to share the width equally; a row is as tall as its tallest child,
/// with shorter children centered in it.
struct AdaptiveGrid: Layout {
    var minimumColumnWidth: CGFloat = 150
    var spacing: CGFloat = 12

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        // Unconstrained width (e.g. an ideal-size query): assume two columns.
        let width = proposal.width ?? (minimumColumnWidth * 2 + spacing)
        let rows = rowHeights(for: subviews, width: width)
        let height = rows.reduce(0, +) + spacing * CGFloat(max(0, rows.count - 1))
        return CGSize(width: width, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let columns = columnCount(for: bounds.width)
        let columnWidth = columnWidth(for: bounds.width, columns: columns)
        let rows = rowHeights(for: subviews, width: bounds.width)
        var y = bounds.minY
        for (row, rowHeight) in rows.enumerated() {
            for column in 0..<columns {
                let index = row * columns + column
                guard index < subviews.count else { break }
                let x = bounds.minX + CGFloat(column) * (columnWidth + spacing)
                subviews[index].place(
                    at: CGPoint(x: x + columnWidth / 2, y: y + rowHeight / 2),
                    anchor: .center,
                    proposal: ProposedViewSize(width: columnWidth, height: nil)
                )
            }
            y += rowHeight + spacing
        }
    }

    private func columnCount(for width: CGFloat) -> Int {
        max(1, Int((width + spacing) / (minimumColumnWidth + spacing)))
    }

    private func columnWidth(for width: CGFloat, columns: Int) -> CGFloat {
        max(0, (width - spacing * CGFloat(columns - 1)) / CGFloat(columns))
    }

    /// The height of each row: its tallest child at the column width.
    private func rowHeights(for subviews: Subviews, width: CGFloat) -> [CGFloat] {
        let columns = columnCount(for: width)
        let proposal = ProposedViewSize(width: columnWidth(for: width, columns: columns), height: nil)
        return stride(from: 0, to: subviews.count, by: columns).map { start in
            subviews[start..<min(start + columns, subviews.count)]
                .map { $0.sizeThatFits(proposal).height }
                .max() ?? 0
        }
    }
}
