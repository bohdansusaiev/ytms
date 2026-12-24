import SwiftUI
import YTMKit

/// Library › Liked Songs: the account's Liked Music playlist, as a collection page.
struct LikedSongsView: View {
    @Environment(Account.self) private var account
    @Environment(Player.self) private var player
    @State private var error: String?
    @State private var selection = RowSelection<SongRow.ID>()

    var body: some View {
        let tracks = account.liked ?? []
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                CollectionHeader(kicker: "Auto playlist", title: "Liked Songs",
                                 art: tracks.first?.thumbnails.url(atLeast: 400),
                                 summary: tracks.summary, tracks: tracks, source: "Liked Songs")
                    .padding(.bottom, 16)
                SongTable(tracks: tracks, source: "Liked Songs", selection: $selection)
            }
            .padding(.horizontal, 4)
            .padding(.bottom, 24)
        }
        .keepsPlace()
        .contentShape(.rect)
        .onTapGesture { selection.clear() }   // the page around the table, as in Finder
        .environment(\.playOrigin, .playlist(PlaylistCard(browseID: "VLLM", title: "Liked Songs",
                                                           subtitle: "Auto playlist",
                                                           thumbnails: tracks.first?.thumbnails ?? [])))
        .pageStatus {
            if !account.isSignedIn {
                ContentUnavailableView("Sign in to see your liked songs", systemImage: "hand.thumbsup",
                                       description: Text("Use the account button in the toolbar."))
            } else if let error, account.liked == nil {
                ContentUnavailableView("Couldn't load Liked Songs", systemImage: "wifi.exclamationmark",
                                       description: Text(error))
            } else if account.liked == nil {
                ProgressView()
            } else if tracks.isEmpty {
                ContentUnavailableView("No liked songs yet", systemImage: "hand.thumbsup")
            }
        }
        .navigationTitle("Liked Songs")
        .task(id: account.identity) {
            error = nil
            guard account.isSignedIn else { return }
            do { try await account.loadLiked() } catch { self.error = error.localizedDescription }
        }
    }
}

extension [Track] {
    /// "212 songs · 13 hr, 4 min": Liked Songs', and the account's own playlist's as it changes here.
    var summary: String {
        let seconds = compactMap(\.duration).reduce(0, +)
        let length = Duration.seconds(seconds).formatted(.units(allowed: [.hours, .minutes], width: .abbreviated))
        // Inflection is an attributed string's: a plain String(localized:) keeps the markdown as it is.
        return String(AttributedString(localized: "^[\(count) song](inflect: true) · \(length)").characters)
    }
}

/// An album or playlist's head: the cover, what it is, its name, who made it, a summary, Play,
/// Shuffle and More.
struct CollectionHeader: View {
    let kicker: String
    let title: String
    /// The album's artists, in the accent; clicking opens the first one's page.
    var by: [BrowseLink] = []
    let art: URL?
    let summary: String
    let tracks: [Track]
    let source: String
    /// An album's or playlist's row in Downloads, for More › Download; nil where it can't be downloaded.
    var download: DownloadItem?
    /// The account's own playlist: who sees it, a pencil for Edit Details beside "…" (whose menu has it too, with
    /// Copy Link and Share), and YouTube Music's Sort menu at the row's end.
    var own: PlaylistSongs?
    /// Songs: the Group menu at the row's end, by date or not.
    var groupsByDate: Binding<Bool>?
    /// The account's own playlist: Add Songs goes to the search under its songs.
    var addSongs: (() -> Void)?
    @Environment(Player.self) private var player
    @Environment(Downloads.self) private var downloads
    @Environment(\.page) private var page
    @Environment(\.playOrigin) private var origin
    /// Edit Details is open, from the pencil or the "…" menu.
    @State private var editingDetails = false
    @State private var confirmingDelete = false

    var body: some View {
        HStack(alignment: .bottom, spacing: 24) {
            ArtworkView(url: art, size: .card, keepsLast: true)
                .frame(width: 188, height: 188)
                .clipShape(.rect(cornerRadius: 10))
                .shadow(color: .black.opacity(0.3), radius: 20, y: 16)
                .contextMenu { if let origin, own == nil { LibraryMenu(item: origin) } }
            VStack(alignment: .leading, spacing: 4) {
                Text(kicker).font(.callout.weight(.semibold)).foregroundStyle(.secondary)
                if let own {
                    PlaylistDetails(songs: own, summary: summary)
                } else {
                    Text(title).font(.largeTitle.bold()).accessibilityAddTraits(.isHeader)
                }
                if !by.isEmpty {
                    Button(by.map(\.name).joined(separator: ", "), action: openArtist)
                        .buttonStyle(.plain)
                        .font(.title3.weight(.semibold))
                        .foregroundStyle(.tint)
                        .contextMenu {
                            if let artist = by.lazy.compactMap(\.artistItem).first { LibraryMenu(item: artist) }
                        }
                }
                if own == nil {
                    Text(summary).foregroundStyle(.secondary)
                }
                ViewThatFits(in: .horizontal) {
                    actions(shortened: false)
                    actions(shortened: true)
                }
                .buttonBorderShape(.capsule)
                .controlSize(.large)
                .fontWeight(.semibold)
                .disabled(tracks.isEmpty)
                .padding(.top, 10)
            }
            .lineLimit(1)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    /// Play, Shuffle and the rest. Where the row is too narrow for every name (`shortened`), Shuffle and Add Songs are
    /// their icons alone: cut short, they said "S…" and "Ad…".
    private func actions(shortened: Bool) -> some View {
        HStack(spacing: 8) {
            Button("Play", systemImage: "play.fill", action: playAll)
                .buttonStyle(.prominent)
                .disabled(tracks.isEmpty)
            Button("Shuffle", systemImage: "shuffle", action: shuffleAll)
                .buttonStyle(.bordered)
                .tint(.primary)   // a plain pill, as in the design; the accent is Play's
                .disabled(tracks.isEmpty)
                .modifier(IconAlone(isOn: shortened, name: "Shuffle"))
            if let addSongs {
                Button("Add Songs", systemImage: "plus", action: addSongs)
                    .buttonStyle(.bordered)
                    .tint(.primary)
                    .modifier(IconAlone(isOn: shortened, name: "Add Songs"))
            }
            if let own {
                Button("Edit Details", systemImage: "pencil") { editingDetails = true }
                    .buttonStyle(.bordered)
                    .buttonBorderShape(.circle)
                    .tint(.primary)
                    .labelStyle(.iconOnly)
                    .help("Edit Details")
                    .disabled(!own.canShape)
                    .popover(isPresented: $editingDetails, arrowEdge: .bottom) {
                        PlaylistDetailsForm(songs: own)
                    }
            }
            Menu {
                Button("Play Next", systemImage: "text.line.first.and.arrowtriangle.forward") {
                    player.playNext(tracks.map(QueueItem.init))
                }
                Button("Add to Queue", systemImage: "text.line.last.and.arrowtriangle.forward") {
                    player.addToQueue(tracks.map(QueueItem.init))
                }
                if let download {
                    let downloaded = downloads.contains(item: download.id)
                    Button(downloaded ? "Remove Download" : "Download",
                           systemImage: downloaded ? "trash" : "arrow.down.circle", action: toggleDownload)
                }
                if let origin, own == nil { LibraryMenu(item: origin) }
                if let own, let link = own.link {
                    Divider()
                    Button("Edit Details…", systemImage: "pencil") { editingDetails = true }
                    Divider()
                    PlaylistLinkItems(link: link)
                    Divider()
                    Button("Delete Playlist…", systemImage: "trash", role: .destructive) {
                        confirmingDelete = true
                    }
                }
            } label: {
                Label("More", systemImage: "ellipsis")
            }
            .menuStyle(.button)
            .buttonStyle(.bordered)
            .buttonBorderShape(.circle)
            .menuIndicator(.hidden)
            .labelStyle(.iconOnly)
            .confirmsDeletion(of: own?.playlist, isPresented: $confirmingDelete) { _ in
                page?.wrappedValue = .home
            }
            Spacer()
            viewMenu
                .pickerStyle(.menu)
                .fixedSize()
                .controlSize(.regular)
                .fontWeight(.regular)
                .foregroundStyle(.secondary)
        }
    }

    /// At the row's end: how the songs are ordered or grouped.
    @ViewBuilder private var viewMenu: some View {
        if let own, !own.sorts.isEmpty {
            Picker("Sort", selection: Bindable(own).sortChoice) {
                ForEach(own.sorts, id: \.self) { Text($0.title).tag(PlaylistSongs.SortChoice.server($0)) }
                Text("Most liked").tag(PlaylistSongs.SortChoice.mostLiked)
            }
            .disabled(own.isSorting || !own.canShape)
            .help("Top voted goes by votes in this playlist, Most liked by likes on YouTube.")
        } else if let groupsByDate {
            Picker("Group", selection: groupsByDate) {
                Text("None").tag(false)
                Text("Date").tag(true)
            }
            .help("Date is when ytms first saw the song in your library.")
        }
    }

    private func playAll() {
        let played = tracks.first.flatMap { origin?.played(starting: $0) }
        player.play(tracks.map(QueueItem.init), from: source, recording: played)
    }

    private func shuffleAll() {
        guard let start = tracks.indices.randomElement() else { return }
        player.isShuffled = true
        player.play(tracks.map(QueueItem.init), startingAt: start, from: source,
                    recording: origin?.played(starting: tracks[start]))
    }

    private func openArtist() {
        if let id = by.lazy.compactMap(\.browseID).first { page?.wrappedValue = .artist(id) }
    }

    private func toggleDownload() {
        guard let download else { return }
        if downloads.contains(item: download.id) {
            downloads.remove(download)
        } else {
            downloads.download(download, tracks: tracks)
        }
    }
}

/// A pill button as its icon in a circle, its name under the pointer: for a row without room for the words.
private struct IconAlone: ViewModifier {
    let isOn: Bool
    let name: LocalizedStringKey

    func body(content: Content) -> some View {
        if isOn {
            content.labelStyle(.iconOnly).buttonBorderShape(.circle).help(name)
        } else {
            content
        }
    }
}
