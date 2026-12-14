import SwiftUI

struct GeneralPane: View {
    @State private var loginItem = LoginItem()
    @AppStorage(LaunchPage.key) private var openOn = LaunchPage.home
    @AppStorage("menuBarExtra") private var showsMenuBarExtra = true
    @AppStorage("menuBarTitle") private var showsMenuBarTitle = false
    @AppStorage(SongNotifications.key) private var notifiesSongChanges = false
    /// Why notifications are off when the toggle was turned on: shown in its caption.
    @State private var notificationProblem: String?

    var body: some View {
        Form {
            Section("Startup") {
                Toggle(isOn: $loginItem.isOn) {
                    Text("Open at login")
                    Text(loginItem.caption)
                }
                Picker("Open on", selection: $openOn) {
                    Text("Home").tag(LaunchPage.home)
                    Text("Where I left off").tag(LaunchPage.lastPage)
                }
                .tint(.primary)
            }
            Section("Menu bar and notifications") {
                Toggle(isOn: $showsMenuBarExtra) {
                    Text("Show ytms in the menu bar")
                    Text("Now playing, Up Next and crossfade, one click away.")
                }
                Toggle("Show the song's title next to it", isOn: $showsMenuBarTitle)
                    .disabled(!showsMenuBarExtra)
                Toggle(isOn: $notifiesSongChanges) {
                    Text("Notify when the song changes")
                    Text(notificationProblem ?? "Only while ytms is in the background.")
                }
                .task(id: notifiesSongChanges) { await confirmNotifications() }
            }
            DiscordSettingsSection()
            UpdatesSettingsSection()
        }
        .formStyle(.grouped)
        .onAppear(perform: loginItem.refresh)
    }

    /// Turned on (or found on): macOS must allow it. Refused, the toggle goes back off and says why.
    private func confirmNotifications() async {
        guard notifiesSongChanges else { return }
        notificationProblem = await SongNotifications.requestPermission()
        if notificationProblem != nil { notifiesSongChanges = false }
    }
}
