import SwiftUI
import YTMKit

/// A piece of a line of names: a name with what it opens, a name with no page, or what's between two names.
struct NamePart: Equatable {
    let text: String
    var item: ShelfItem?

    var isSeparator: Bool { text == ", " }
}

extension [BrowseLink] {
    /// "Artist, Artist": each opens their page, if YouTube Music has one.
    var nameParts: [NamePart] {
        enumerated().flatMap { n, artist in
            (n > 0 ? [NamePart(text: ", ")] : []) + [NamePart(text: artist.name, item: artist.artistItem)]
        }
    }
}

/// Names on a line. Those with a page open it on a click, unless `isLinked` is off: in a list that scrolls, links were
/// a fifth of what a row costs to build.
struct NameLine: View {
    let parts: [NamePart]
    var isLinked = true
    @Environment(\.page) private var page

    var body: some View {
        if isLinked, parts.count == 1, let item = parts[0].item {
            // One name, as in most rows: all of the text is the link. Looking up where names are drawn costs far more,
            // and with Keyboard navigation on every row has its links from the start.
            Button { if let target = item.page { page?.wrappedValue = target } } label: { NameText(parts: parts) }
                .buttonStyle(RowLinkStyle())
                .accessibilityHint(item.opensHint)
                .contextMenu { LibraryMenu(item: item) }
        } else if isLinked, parts.contains(where: { $0.item != nil }) {
            NameText(parts: parts)
                // VoiceOver has the links; the text only for a name that isn't one.
                .accessibilityHidden(parts.allSatisfy { $0.item != nil || $0.isSeparator })
                .modifier(NameLinks(parts: parts))
        } else {
            NameText(parts: parts)
        }
    }
}

/// The names as one text, links or not. So nothing moves as they become links under the pointer: they're spaced, cut
/// short and mixed with right-to-left names just as before.
private struct NameText: View {
    let parts: [NamePart]
    @Environment(\.linkedNames) private var links

    var body: some View {
        if let links {
            parts.enumerated().reduce(Text(verbatim: "")) { line, part in
                var name = Text(verbatim: part.element.text)
                if links.pointed == part.offset {
                    name = name.underline()
                    if links.isPressed { name = name.foregroundStyle(.primary.opacity(0.7)) }
                }
                return line + name.customAttribute(NamePlace(index: part.offset))
            }
        } else {
            let text = Text(verbatim: parts.map(\.text).joined())
            if parts.contains(where: { $0.text.mayMoveOnceRead }) {
                text.overlayPreferenceValue(Text.LayoutKey.self) { _ in }
            } else {
                text
            }
        }
    }
}

private extension String {
    /// Cut short, a line that isn't all in Latin, Greek or Cyrillic letters is drawn a little differently once its
    /// layout is read, as links need: Arabic some 2 pt aside, Korean with another "…". So such a line's is read at rest
    /// too. Not every line's: that's half as much work again.
    var mayMoveOnceRead: Bool { unicodeScalars.contains { $0.value >= 0x590 } }
}

/// Puts a clear button over each name with a page, wherever in the view a `NameText` drew it. No link pointer: the page
/// it opens takes it away under the pointer, and SwiftUI then leaves the hand on for the whole window.
struct NameLinks: ViewModifier {
    let parts: [NamePart]
    @Environment(\.page) private var page
    @State private var links = LinkedNames()

    func body(content: Content) -> some View {
        content
            .environment(\.linkedNames, links)
            .overlayPreferenceValue(Text.LayoutKey.self) { texts in
                GeometryReader { view in
                    ForEach(Array(parts.enumerated()), id: \.offset) { n, part in
                        if let item = part.item { link(n, part.text, to: item, in: texts, view) }
                    }
                }
            }
    }

    private func link(_ n: Int, _ name: String, to item: ShelfItem, in texts: Text.LayoutKey.Value,
                      _ view: GeometryProxy) -> some View {
        // A name with no room left is at the line's "…", for VoiceOver and the keyboard only.
        let shown = Self.frame(of: n, in: texts, view)
        let frame = shown ?? Self.frame(of: nil, in: texts, view) ?? .zero
        return Button { if let target = item.page { page?.wrappedValue = target } } label: {
            Color.clear.contentShape(.rect)
        }
        .buttonStyle(NameLinkStyle(index: n, links: $links))
        .accessibilityLabel(name)
        .accessibilityHint(item.opensHint)
        .contextMenu { LibraryMenu(item: item) }
        .frame(width: frame.width, height: frame.height)
        .offset(x: frame.minX, y: frame.minY)
        .allowsHitTesting(shown != nil)
    }

    /// Where a name is in `view`; nil for the last piece there is.
    private static func frame(of name: Int?, in texts: Text.LayoutKey.Value, _ view: GeometryProxy) -> CGRect? {
        for text in texts {
            let runs = text.layout.flatMap { $0 }.filter { $0[NamePlace.self] != nil }
            let its = name == nil ? runs.suffix(1) : runs.filter { $0[NamePlace.self]?.index == name }[...]
            guard let first = its.first else { continue }
            let origin = view[text.origin]
            return its.reduce(first.typographicBounds.rect) { $0.union($1.typographicBounds.rect) }
                .offsetBy(dx: origin.x, dy: origin.y)
        }
        return nil
    }
}

/// The name under the pointer is underlined, and dims while it's pressed; the text it's over does both.
private struct NameLinkStyle: ButtonStyle {
    let index: Int
    @Binding var links: LinkedNames

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .onHover { links.pointed = $0 ? index : links.pointed == index ? nil : links.pointed }
            .onChange(of: configuration.isPressed) { links.isPressed = $1 }
    }
}

private extension ShelfItem {
    /// What a click on its name does, for VoiceOver.
    var opensHint: LocalizedStringKey { isArtist ? "Shows the artist" : "Shows the album" }
}

/// The names in a view are links, and which one the pointer is on.
struct LinkedNames: Equatable {
    var pointed: Int?
    var isPressed = false
}

/// Which of the names a stretch of text is.
private struct NamePlace: TextAttribute {
    let index: Int
}

extension EnvironmentValues {
    @Entry fileprivate var linkedNames: LinkedNames?
}
