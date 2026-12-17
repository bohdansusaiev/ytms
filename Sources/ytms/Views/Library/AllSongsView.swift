import SwiftUI
import YTMKit

struct AllSongsView: View {
    @Environment(Account.self) private var account
    @AppStorage("groupsSongsByDate") private var groupByDate = false
    @State private var loading = false
    @State private var error: String?
    @State private var selection = RowSelection<SongRow.ID>()

    var body: some View {
        let items = account.library.sections[.songs] ?? []
        let groups = groupByDate ? LibraryDateGroup.grouped(items, dates: account.library.savedDates) : []
        let tracks = (groupByDate ? groups.flatMap(\.items) : items).compactMap(\.track)
        let headings = Dictionary(uniqueKeysWithValues: groups.compactMap { group in
            group.items.first?.track.map { ($0.videoID, group.title) }
        })
        let hasSnapshot = account.library.sections[.songs] != nil
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                CollectionHeader(kicker: "Library", title: "All Songs",
                                 art: tracks.first?.thumbnails.url(atLeast: 400),
                                 summary: tracks.summary, tracks: tracks, source: "All Songs",
                                 groupsByDate: $groupByDate)
                    .padding(.bottom, 16)
                SongTable(tracks: tracks, source: "All Songs", selection: $selection, dateHeadings: headings)
            }
            .padding(.horizontal, 4)
            .padding(.bottom, 24)
        }
        .contentShape(.rect)
        .onTapGesture { selection.clear() }
        .onChange(of: groupByDate) { selection.clear() }
        .pageStatus {
            if !account.isSignedIn {
                ContentUnavailableView("Sign in to see your library", systemImage: "music.note",
                                       description: Text("Use the account button in the toolbar."))
            } else if let error, !hasSnapshot {
                ContentUnavailableView("Couldn't load All Songs", systemImage: "wifi.exclamationmark",
                                       description: Text(error))
            } else if !hasSnapshot && loading {
                ProgressView()
            } else if tracks.isEmpty {
                ContentUnavailableView("No songs in your library yet", systemImage: "music.note")
            }
        }
        .navigationTitle("All Songs")
        .task(id: account.identity) {
            error = nil
            guard account.isSignedIn else { return }
            loading = true
            defer { loading = false }
            do {
                await account.libraryEditsDone()
                let edits = account.library.edits[.songs]
                let items = try await ytm.libraryItems(.songs)
                guard !Task.isCancelled else { return }
                account.library.replace(.songs, with: items, asOf: edits)
            } catch is CancellationError {
                return
            } catch {
                self.error = error.localizedDescription
            }
        }
    }
}
