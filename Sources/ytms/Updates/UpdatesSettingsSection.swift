import SwiftUI

/// Settings › General › Updates: how often ytms looks for a new version, and a look right now.
/// `UpdateChecker` reads the same default.
struct UpdatesSettingsSection: View {
    @Environment(UpdateChecker.self) private var updates
    @Environment(\.openWindow) private var openWindow
    @AppStorage(UpdateFrequency.key) private var frequency = UpdateFrequency.standard

    var body: some View {
        Section("Updates") {
            Picker(selection: $frequency) {
                ForEach(UpdateFrequency.allCases) { Text($0.title).tag($0) }
            } label: {
                Text("Check for updates")
                Text("New versions come from ytms's releases on GitHub.")
            }
            .disabled(updates.currentVersion == nil)
            LabeledContent {
                if updates.available != nil {
                    Button("View Update…", action: viewUpdate)
                } else {
                    Button("Check Now", action: checkNow)
                        .disabled(updates.currentVersion == nil || updates.isChecking)
                }
            } label: {
                Text(updates.currentVersion.map { "Version \($0)" } ?? "Your own copy of ytms")
                Text(status)
            }
        }
    }

    private var status: String {
        guard updates.currentVersion != nil else { return "Updates are off in this copy." }
        if updates.isChecking { return "Checking…" }
        if let available = updates.available { return "Version \(available.version) is available." }
        if updates.checkError != nil { return "Couldn't check for updates." }
        guard let last = updates.lastChecked else { return "Not checked yet." }
        return "Up to date. Last checked \(last.formatted(date: .abbreviated, time: .shortened))."
    }

    private func checkNow() {
        Task { await updates.check(userAsked: true) }
    }

    private func viewUpdate() { UpdateWindow.show(openWindow) }
}
