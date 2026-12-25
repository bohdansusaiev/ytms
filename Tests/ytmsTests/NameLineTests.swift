import AppKit
import SwiftUI
import Testing
import YTMKit
@testable import ytms

/// A line of names looks the same as text and as links, or it jumps under the pointer: it did where the names didn't all
/// fit, each cut short on its own ("Above & Beyond, Rich…" became "Abov…, Richa…, Zoë J…").
@MainActor struct NameLineTests {
    nonisolated static let lines = [["Queen"], ["Above & Beyond", "Richard Bedford", "Zoë Johnston"],
                                    ["AVY", "LTJ", "P", "Ty", "V"], ["Кино", "Björk"], ["أم كلثوم", "Queen", "فيروز"],
                                    ["宇多田ヒカル", "Y"], ["방탄소년단", "아이유"], ["فيروز وأم كلثوم"], ["국립국악원 정악단"]]

    @Test(arguments: lines, [20.0, 45, 60, 80, 104, 150, 400]) func linksChangeNothing(names: [String], width: Double) throws {
        let parts = names.map { BrowseLink(name: $0, browseID: "UC" + $0) }.nameParts
        let text = try picture(NameLine(parts: parts, isLinked: false), width: width)
        #expect(try picture(NameLine(parts: parts), width: width) == text)
        #expect(try picture(Color.clear, width: width) != text, "there's something to see")
    }

    private func picture(_ line: some View, width: Double) throws -> Data {
        let view = NSHostingView(rootView: line.lineLimit(1).foregroundStyle(.secondary)
            .frame(width: width, height: 20, alignment: .leading).background(.white))
        view.appearance = NSAppearance(named: .aqua)
        view.frame = NSRect(x: 0, y: 0, width: width, height: 20)
        view.layoutSubtreeIfNeeded()
        let bitmap = try #require(view.bitmapImageRepForCachingDisplay(in: view.bounds))
        view.cacheDisplay(in: view.bounds, to: bitmap)
        return try #require(bitmap.tiffRepresentation)
    }
}
