import Testing
@testable import ytms
import YTMKit

/// Choosing rows in a song table, as Finder and Music do.
struct RowSelectionTests {
    private let rows = ["a", "b", "c", "d", "e"]

    @Test func clickChoosesOne() {
        var chosen = RowSelection<String>()
        chosen.click("b")
        chosen.click("d")
        #expect(chosen.ids == ["d"])
        #expect(chosen.anchor == "d")
    }

    @Test func commandClickAddsOrTakesOut() {
        var chosen = RowSelection<String>()
        chosen.click("a")
        chosen.click("c", command: true)
        #expect(chosen.ids == ["a", "c"])
        chosen.click("a", command: true)
        #expect(chosen.ids == ["c"], "taken out")
        #expect(chosen.anchor == "a", "a ⇧-click runs from the row ⌘-clicked last")
    }

    @Test func shiftClickRunsFromTheAnchor() {
        var chosen = RowSelection<String>()
        chosen.click("b")
        chosen.click("d", shift: true, in: rows)
        #expect(chosen.ids == ["b", "c", "d"])
        chosen.click("a", shift: true, in: rows)
        #expect(chosen.ids == ["a", "b"], "from the same anchor, upwards, the last run replaced")
        chosen.click("e", command: true)
        chosen.click("c", command: true, shift: true, in: rows)
        #expect(chosen.ids == ["a", "b", "c", "d", "e"], "⌘⇧ adds the run from the new anchor")
    }

    @Test func shiftClickWithoutAnAnchorIsAClick() {
        var chosen = RowSelection<String>()
        chosen.click("c", shift: true, in: rows)
        #expect(chosen.ids == ["c"])
        #expect(chosen.anchor == "c")
    }

    @Test func selectAllAndClear() {
        var chosen = RowSelection<String>()
        chosen.selectAll(rows)
        #expect(chosen.ids == Set(rows))
        chosen.clear()
        #expect(chosen.isEmpty)
        #expect(chosen.anchor == nil)
    }

    /// A right-click on a row not chosen makes it the choice; on one chosen, the others stay.
    @Test func rightClickPicks() {
        var chosen = RowSelection<String>()
        chosen.click("a")
        chosen.click("b", command: true)
        chosen.pick("b")
        #expect(chosen.ids == ["a", "b"])
        chosen.pick("d")
        #expect(chosen.ids == ["d"])
    }

    /// Next: the row chosen goes on with the music, to the nearest one with the new song; to none if it isn't here.
    @Test func theRowThatPlaysStaysChosen() {
        let rows = zip(["a", "b", "c", "d", "e"], ["one", "two", "one", "three", "two"]).map { (id: $0, song: $1) }
        var chosen = RowSelection<String>()
        chosen.click("c")
        chosen.follow(from: "one", to: "two", in: rows)
        #expect(chosen.ids == ["b"])
        chosen.follow(from: "two", to: "one", in: rows)
        #expect(chosen.ids == ["c"], "the one below, of two as near")
        chosen.follow(from: "one", to: "elsewhere", in: rows)
        #expect(chosen.isEmpty)
    }

    @Test func rowsChosenForSomethingElseStay() {
        let rows = zip(["a", "b", "c"], ["one", "two", "three"]).map { (id: $0, song: $1) }
        var chosen = RowSelection<String>()
        chosen.pick("c")   // a right-click, while the first plays
        chosen.follow(from: "one", to: "two", in: rows)
        #expect(chosen.ids == ["c"])
        chosen.selectAll(["a", "b", "c"])
        chosen.follow(from: "one", to: "two", in: rows)
        #expect(chosen.ids == ["a", "b", "c"])
    }

    /// A playlist's row is its entry, which stays with the song as it moves. Elsewhere rows are told apart by place
    /// and song: the same song twice is two rows, and a row's id survives the list loading more below it.
    @Test func rowsWithTheSameSong() {
        let song = Track(videoID: "v", title: "", artists: [], album: nil, duration: nil, thumbnails: [],
                         isExplicit: false)
        let one = SongRow(index: 0, track: song).id, again = SongRow(index: 3, track: song).id
        var chosen = RowSelection<SongRow.ID>()
        chosen.click(again)
        #expect(!chosen.contains(one))
        #expect(chosen.contains(SongRow(index: 3, track: song).id))
        var entry = song
        entry.setVideoID = "e1"
        #expect(SongRow(index: 0, track: entry).id == SongRow(index: 7, track: entry).id, "an entry moved is one row")
    }
}
