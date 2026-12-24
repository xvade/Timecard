import CoreLocation
import SwiftUI
import TimecardKit
import UIKit

/// App settings, presented as a sheet from the home screen's Data menu. Currently
/// holds location tracking: on/off and how often a position is recorded.
struct SettingsView: View {
    @ObservedObject var tracker: LocationTracker
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Toggle("Track Location", isOn: $tracker.isEnabled)
                    Picker("Record Every", selection: $tracker.interval) {
                        ForEach(LocationSampler.intervalOptions, id: \.self) { seconds in
                            Text(Self.label(for: seconds)).tag(seconds)
                        }
                    }
                    .disabled(!tracker.isEnabled)
                } header: {
                    Text("Location")
                } footer: {
                    Text("Records your position in the background to Timecard-Locations.csv. More frequent recording uses more battery.")
                }

                if tracker.isEnabled, let message = permissionMessage {
                    Section {
                        Text(message)
                            .font(.subheadline)
                        Button("Open Settings") {
                            if let url = URL(string: UIApplication.openSettingsURLString) {
                                UIApplication.shared.open(url)
                            }
                        }
                    }
                }

                if let problem = tracker.lastWriteError {
                    Section {
                        Label("The latest location couldn't be saved. \(problem)", systemImage: "exclamationmark.triangle.fill")
                            .font(.subheadline)
                            .foregroundStyle(.red)
                            .accessibilityIdentifier("location-write-error")
                    }
                }

                if let sample = tracker.lastSample {
                    Section("Last Recorded") {
                        LabeledContent("Time", value: sample.time.formatted(date: .abbreviated, time: .standard))
                        LabeledContent("Latitude", value: String(format: "%.6f", sample.latitude))
                        LabeledContent("Longitude", value: String(format: "%.6f", sample.longitude))
                    }
                }
            }
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }

    /// Guidance when permission blocks tracking (or limits it), else nil.
    private var permissionMessage: String? {
        switch tracker.authorizationStatus {
        case .denied, .restricted:
            return "Location access is off for Timecard, so nothing is being recorded. Allow it in Settings."
        case .authorizedWhenInUse:
            return "Tracking continues in the background, but stops if the app is closed. Choose “Always” in Settings to have it resume automatically."
        default:
            return nil
        }
    }

    /// "15 seconds", "1 minute", "1 hour", …
    private static func label(for seconds: TimeInterval) -> String {
        let formatter = DateComponentsFormatter()
        formatter.unitsStyle = .full
        formatter.allowedUnits = [.hour, .minute, .second]
        return formatter.string(from: seconds) ?? "\(Int(seconds)) seconds"
    }
}

#Preview {
    SettingsView(tracker: .shared)
}
