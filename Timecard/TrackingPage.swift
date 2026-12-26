import SwiftUI

/// The frame the med and misc pages share: a title, the page's own record
/// buttons, the most recent entry (its date and time editable, with a delete
/// button), and the way back to Home.
///
/// A page is pulled over Home from one edge and goes back the way it came:
/// `returnEdge` is that edge. The med page comes down from the top, so it
/// leaves with a swipe up and its handle is at the bottom; the misc page comes
/// up from the bottom, so it leaves with a swipe down and its handle is at the
/// top. Accessibility identifiers are `<idPrefix>-close`, `-last-time`,
/// `-last-delete` and `-none`, plus the one the page gives its headline.
struct TrackingPage<Buttons: View>: View {
    /// What the page shows of its most recent entry.
    struct LastEntry {
        /// What was recorded, when there is more to say than the time ("40 mg"),
        /// and the accessibility identifier it goes by.
        var headline: (text: String, identifier: String)?
        var time: Date
    }

    let title: String
    let idPrefix: String
    let returnEdge: VerticalEdge
    /// The label beside the most recent entry's date and time.
    let timeLabel: String
    let last: LastEntry?
    /// A write that failed, to tell the user about; cleared when dismissed.
    @Binding var failure: String?
    let onChangeTime: (Date) -> Void
    let onDelete: () -> Void
    /// Returns to Home.
    let onClose: () -> Void
    @ViewBuilder let buttons: () -> Buttons

    @State private var isConfirmingDelete = false

    var body: some View {
        VStack(spacing: 20) {
            if returnEdge == .bottom { closeHandle }

            Text(title)
                .font(.title2.weight(.semibold))
                .padding(.top, 8)

            buttons()

            lastEntryCard

            Spacer(minLength: 0)

            if returnEdge == .top { closeHandle }
        }
        .padding()
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(.systemBackground).ignoresSafeArea())
        .contentShape(Rectangle())
        // Swipe toward the edge the page came from, anywhere on it, to go back.
        .simultaneousGesture(
            DragGesture(minimumDistance: 30).onEnded { value in
                let vertical = value.translation.height, horizontal = value.translation.width
                let towardEdge = returnEdge == .top ? -vertical : vertical
                if towardEdge > 60, abs(vertical) > abs(horizontal) { onClose() }
            }
        )
        .confirmationDialog("Delete this entry?", isPresented: $isConfirmingDelete, titleVisibility: .visible) {
            Button("Delete Entry", role: .destructive, action: onDelete)
            Button("Cancel", role: .cancel) {}
        }
        .alert(
            "Couldn't Save",
            isPresented: Binding(get: { failure != nil }, set: { if !$0 { failure = nil } })
        ) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(failure ?? "")
        }
    }

    /// The handle on the edge the page came from: tap it, or swipe toward it.
    private var closeHandle: some View {
        Button(action: onClose) {
            VStack(spacing: 4) {
                if returnEdge == .top {
                    Image(systemName: "chevron.compact.up").font(.title)
                }
                Text(returnEdge == .top ? "Swipe up to go back" : "Swipe down to go back")
                    .font(.footnote)
                if returnEdge == .bottom {
                    Image(systemName: "chevron.compact.down").font(.title)
                }
            }
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 8)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Back to timers")
        .accessibilityIdentifier("\(idPrefix)-close")
    }

    /// The most recent entry, with its time editable and a delete button.
    @ViewBuilder
    private var lastEntryCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Most recent")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(.secondary)
            if let last {
                if let headline = last.headline {
                    Text(headline.text)
                        .font(.system(size: 40, weight: .bold, design: .rounded).monospacedDigit())
                        .accessibilityIdentifier(headline.identifier)
                }
                DatePicker(
                    timeLabel,
                    selection: Binding(get: { last.time }, set: onChangeTime),
                    in: ...Date(),
                    displayedComponents: [.date, .hourAndMinute]
                )
                .accessibilityIdentifier("\(idPrefix)-last-time")
                Button(role: .destructive) {
                    isConfirmingDelete = true
                } label: {
                    Label("Delete", systemImage: "trash")
                }
                .accessibilityIdentifier("\(idPrefix)-last-delete")
            } else {
                Text("Nothing recorded yet")
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("\(idPrefix)-none")
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding()
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(Color(.secondarySystemBackground))
        )
    }
}

/// The look of a record button on a tracking page.
struct TrackingButtonLabel: View {
    let text: String

    var body: some View {
        Text(text)
            .font(.title2.weight(.semibold).monospacedDigit())
            .frame(maxWidth: .infinity, minHeight: 96)
            .background(Color.accentColor.opacity(0.18))
            .foregroundStyle(Color.primary)
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(Color.accentColor.opacity(0.5), lineWidth: 1)
            )
    }
}
