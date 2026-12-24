import SwiftUI

/// How far down a page is scrolled, kept with its visit. Not observed: scrolling updates nothing.
@MainActor final class PagePlace {
    var offset: CGFloat = 0
    /// Where the page was when it was left, until it's back there, scrolled by hand, or two seconds are up.
    private(set) var goal: CGFloat?
    private var until = Date.distantPast

    /// The page is about to show again.
    func comeBack() {
        goal = offset > 0 ? offset : nil
        until = .now.addingTimeInterval(2)
    }

    func isScrolledByHand() { goal = nil }

    /// The page is at `offset` now; where it should still go, if it isn't back yet.
    func moved(to offset: CGFloat) -> CGFloat? {
        if let goal, abs(offset - goal) > 1, Date.now < until { return goal }
        goal = nil
        self.offset = offset
        return nil
    }
}

/// The place of the page that shows, for whichever one that is.
@MainActor final class PagePlaces {
    private(set) var page: AnyHashable?
    private(set) var current = PagePlace()
    /// The one of the page before.
    private(set) var previous = PagePlace()

    /// `page`'s, a new one at the top if it wasn't this page that showed.
    func place(of page: AnyHashable) -> PagePlace {
        if self.page != page { show(page, at: PagePlace()) }
        return current
    }

    func show(_ page: AnyHashable, at place: PagePlace) {
        (self.page, current, previous) = (page, place, current)
    }
}

extension EnvironmentValues {
    @Entry var pagePlace: PagePlace?
}

extension View {
    /// For a page's own scroll view: Back and Forward find it where it was left.
    func keepsPlace() -> some View { modifier(KeepsPlace()) }
}

private struct KeepsPlace: ViewModifier {
    private struct Extent: Equatable {
        var offset: CGFloat, height: CGFloat
    }

    @Environment(\.pagePlace) private var place
    @State private var position = ScrollPosition()

    func body(content: Content) -> some View {
        content
            .scrollPosition($position)
            .onScrollGeometryChange(for: Extent.self) {
                Extent(offset: $0.contentOffset.y + $0.contentInsets.top, height: $0.contentSize.height)
            } action: { old, new in
                moved(from: old, to: new)
            }
            .onScrollPhaseChange { _, phase in if phase == .interacting { place?.isScrolledByHand() } }
            .onAppear { if let goal = place?.goal { position.scrollTo(y: goal) } }
    }

    private func moved(from old: Extent, to new: Extent) {
        guard let goal = place?.moved(to: new.offset), new.height != old.height else { return }
        position.scrollTo(y: goal)   // more of the page has come: it may reach by now
    }
}
