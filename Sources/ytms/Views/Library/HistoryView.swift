import SwiftUI
import YTMKit

/// Library › History, as in the design: under the page's heading, what the account played lately
/// in YouTube Music's groups ("Today", "Last week", "November 2026"), a song to a row.
struct HistoryView: View {
    @Environment(Account.self) private var account
    private var sections: [HistorySection]? { account.library.history }
    @State private var error: String?

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                Text("History")
                    .font(.system(size: 28, weight: .heavy))
                    .padding(.bottom, 2)   // with a group's 14 over its heading, the design's 16
                    .accessibilityAddTraits(.isHeader)
                ForEach(sections ?? []) { section in
                    Section {
                        ForEach(section.items) { item in
                            HistoryRow(item: item, group: section.items, remove: remove)
                        }
                    } header: {
                        Text(section.title)
                            .font(.system(size: 15, weight: .bold))
                            .padding(.top, 14)
                            .padding(.bottom, 2)
                            .accessibilityAddTraits(.isHeader)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 4)
            .padding(.bottom, 24)
        }
        .keepsPlace()
        .pageStatus {
            if !account.isSignedIn {
                ContentUnavailableView("Sign in to see your history", systemImage: "clock",
                                       description: Text("Use the account button in the toolbar."))
            } else if let error, sections == nil {
                ContentUnavailableView("Couldn't load History", systemImage: "wifi.exclamationmark",
                                       description: Text(error))
            } else if sections == nil {
                ProgressView()
            } else if sections?.isEmpty == true {
                ContentUnavailableView("Nothing played yet", systemImage: "clock",
                                       description: Text("Songs you play show up here."))
            }
        }
        .navigationTitle("History")
        .task(id: [account.identity, account.restrictedMode] as [AnyHashable]) { await load() }
    }

    private func load() async {
        error = nil
        guard account.isSignedIn else { return }
        do {
            try await account.library.loadHistory(force: true)
        } catch {
            self.error = error.localizedDescription
        }
    }

    /// Takes the song out of History; its row goes once YouTube Music has done it.
    private func remove(_ item: HistoryItem) {
        guard let token = item.feedbackToken else { return }
        let owner = account.identity
        Task {
            do {
                try await ytm.removeFromHistory(token)
                guard owner == account.identity else { return }
                withAnimation {
                    account.library.history = sections?.compactMap { section in
                        var section = section
                        section.items.removeAll { $0.id == item.id }
                        return section.items.isEmpty ? nil : section
                    }
                }
            } catch {
                account.problem = error.localizedDescription
            }
        }
    }
}
