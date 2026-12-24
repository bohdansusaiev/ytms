import SwiftUI
import YTMKit

/// Subscribes the account to an artist's channel, or unsubscribes it: the button changes at once,
/// and changes back if YouTube says no. Hidden while signed out.
struct SubscribeButton: View {
    let artist: ArtistCard
    let channelID: String
    @State private var isSubscribed: Bool
    @State private var pending = 0
    @Environment(Account.self) private var account

    init(artist: ArtistCard, channelID: String, isSubscribed: Bool) {
        self.artist = artist
        self.channelID = channelID
        _isSubscribed = State(initialValue: isSubscribed)
    }

    var body: some View {
        if account.isSignedIn {
            Button(action: toggle) {
                if isSubscribed {
                    Label("Subscribed", systemImage: "checkmark")
                } else {
                    Text("Subscribe")
                }
            }
            .onChange(of: account.library.subscribedIDs.contains(artist.browseID)) { _, value in
                isSubscribed = value
            }
        }
    }

    private func toggle() {
        let subscribe = !isSubscribed
        isSubscribed = subscribe
        account.pages.forget(.artist(artist.browseID))   // it says whether it's subscribed to
        pending += 1
        Task {
            let ended = await account.setInLibrary(.artist(artist), subscribe, was: !subscribe, channelID: channelID)
                .value
            pending -= 1
            if pending == 0 { isSubscribed = ended }   // clicked twice, the first answer is old news
        }
    }
}
