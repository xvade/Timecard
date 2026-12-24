import SwiftUI
import TimecardKit

/// The Home grid: three columns of buttons that fill the space they are given
/// and never scroll, with a bottom row that is always back / home / more.
///
/// As many rows as fit (at ``minimumRowHeight``) are used, and the rows share
/// the height equally, so the navigation row sits exactly at the bottom and its
/// three buttons are the same size as every other button. Items that don't fit
/// go on further pages, which the more button (three dots, bottom right) steps
/// through. Every cell is built up front; nothing is lazy.
struct PagedGrid<Item: Identifiable, Cell: View, Placeholder: View>: View {
    /// Everything in the folder (or search), in display order.
    let items: [Item]
    /// The page asked for; clamped to the pages that exist.
    let page: Int
    let canGoBack: Bool
    let canGoHome: Bool
    let onBack: () -> Void
    let onHome: () -> Void
    /// Called with the current number of pages (always more than one).
    let onMore: (_ pageCount: Int) -> Void
    @ViewBuilder let cell: (Item) -> Cell
    /// Shown in place of the buttons when there are no items.
    @ViewBuilder let placeholder: () -> Placeholder

    static var columns: Int { 3 }
    static var spacing: CGFloat { 8 }
    /// The shortest a row may be; more rows are added only while each can be at
    /// least this tall (the standard minimum tap target is 44).
    static var minimumRowHeight: CGFloat { 52 }

    var body: some View {
        GeometryReader { geometry in
            let rows = GridPaging.rowCount(
                availableHeight: Double(geometry.size.height),
                minimumRowHeight: Double(Self.minimumRowHeight),
                spacing: Double(Self.spacing)
            )
            let rowHeight = max(0, (geometry.size.height - Self.spacing * CGFloat(rows - 1)) / CGFloat(rows))
            let itemsPerPage = (rows - 1) * Self.columns
            let pageCount = GridPaging.pageCount(itemCount: items.count, itemsPerPage: itemsPerPage)
            let range = GridPaging.itemRange(page: page, itemCount: items.count, itemsPerPage: itemsPerPage)
            let shown = Array(items[range])
            let shownPage = itemsPerPage > 0 ? range.lowerBound / itemsPerPage : 0

            VStack(spacing: Self.spacing) {
                if items.isEmpty {
                    placeholder()
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    ForEach(0..<(rows - 1), id: \.self) { row in
                        HStack(spacing: Self.spacing) {
                            ForEach(0..<Self.columns, id: \.self) { column in
                                let index = row * Self.columns + column
                                Group {
                                    if index < shown.count {
                                        cell(shown[index]).id(shown[index].id)
                                    } else {
                                        Color.clear
                                    }
                                }
                                .frame(maxWidth: .infinity, maxHeight: .infinity)
                            }
                        }
                        .frame(height: rowHeight)
                    }
                }

                HStack(spacing: Self.spacing) {
                    // An arrow that goes right, then doubles back: undo the last step.
                    NavigationCell(
                        systemImage: "arrow.uturn.backward", label: "Back", identifier: "nav-back",
                        isEnabled: canGoBack, action: onBack
                    )
                    NavigationCell(
                        systemImage: "house", label: "Home", identifier: "nav-home",
                        isEnabled: canGoHome, action: onHome
                    )
                    NavigationCell(
                        systemImage: "ellipsis", label: "More", identifier: "nav-more",
                        caption: pageCount > 1 ? "\(shownPage + 1) / \(pageCount)" : nil,
                        isEnabled: pageCount > 1, action: { onMore(pageCount) }
                    )
                }
                .frame(height: rowHeight)
            }
        }
    }
}

/// One of the three fixed buttons in the grid's bottom row.
private struct NavigationCell: View {
    let systemImage: String
    let label: String
    let identifier: String
    /// Small text under the symbol (the page number on the more button).
    var caption: String?
    let isEnabled: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 2) {
                Image(systemName: systemImage)
                    .font(.title3.weight(.semibold))
                if let caption {
                    Text(caption)
                        .font(.caption2)
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color(.secondarySystemBackground))
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(Color(.separator), lineWidth: 1)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!isEnabled)
        .opacity(isEnabled ? 1 : 0.35)
        .accessibilityLabel(label)
        .accessibilityValue(caption.map { "Page \($0.replacingOccurrences(of: " / ", with: " of "))" } ?? "")
        .accessibilityIdentifier(identifier)
    }
}
