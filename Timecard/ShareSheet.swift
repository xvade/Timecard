import SwiftUI
import UIKit

/// Bridges `UIActivityViewController` into SwiftUI so exported data can be sent
/// via AirDrop, Messages, Mail, "Save to Files", and so on.
///
/// We share a file URL (the generated `.csv`) rather than raw text, so the
/// receiving device — e.g. your laptop over AirDrop — saves it directly as a
/// spreadsheet-ready CSV file.
struct ShareSheet: UIViewControllerRepresentable {
    /// Items to share; typically a single CSV file URL.
    let items: [Any]

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }

    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}
