import SwiftUI

/// Floating sidebar peek when the sidebar is hidden and "Show sidebar on hover" is enabled:
/// hovering the leading edge below the top bar slides the sidebar over the page without reflowing it.
struct SidebarHoverPeek: View {
    let enabled: Bool
    let sidebarHidden: Bool
    let width: CGFloat
    let inset: CGFloat
    @Binding var selection: SidebarItem
    @Binding var query: String
    let searchFocusRequest: Int
    var searchContext = SearchContext()
    let search: () -> Void
    let cover: Namespace.ID
    @Binding var showsUpNext: Bool
    let reveal: FullScreenReveal

    @State private var isPeeking = false
    @State private var edgeHovered = false
    @State private var panelHovered = false
    @State private var pendingTask: Task<Void, Never>?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var active: Bool { enabled && sidebarHidden }

    var body: some View {
        ZStack(alignment: .topLeading) {
            if active {
                // Trigger strip along the window's leading edge, below the traffic lights and top bar.
                Color.clear
                    .frame(width: 12)
                    .frame(maxHeight: .infinity)
                    .padding(.top, WindowChrome.barHeight)
                    .contentShape(.rect)
                    .onHover { hovering in
                        edgeHovered = hovering
                        scheduleUpdate()
                    }
            }
            if active && isPeeking {
                Sidebar(selection: $selection, query: $query, searchFocusRequest: searchFocusRequest,
                        searchContext: searchContext, search: search, cover: cover,
                        showsUpNext: $showsUpNext, isPeek: true)
                    .frame(width: width)
                    .padding(EdgeInsets(top: WindowChrome.barHeight + 4, leading: inset, bottom: inset,
                                        trailing: inset))
                    .followsMenuBar(reveal)
                    .shadow(color: .black.opacity(0.18), radius: 16, y: 6)
                    .onHover { hovering in
                        panelHovered = hovering
                        scheduleUpdate()
                    }
                    .transition(.slide(from: .leading, reduceMotion: reduceMotion)
                        .animation(reduceMotion ? nil : .snappy(duration: 0.25)))
            }
        }
        .animation(reduceMotion ? nil : .snappy(duration: 0.25), value: isPeeking)
        .onChange(of: active) { _, isActive in
            if !isActive { reset() }
        }
        .onChange(of: selection) { _, _ in
            if isPeeking { reset() }
        }
        .onDisappear(perform: reset)
    }

    private func scheduleUpdate() {
        pendingTask?.cancel()
        if edgeHovered || panelHovered {
            guard !isPeeking else { return }
            pendingTask = Task {
                try? await Task.sleep(for: .milliseconds(100))
                guard !Task.isCancelled, active, edgeHovered || panelHovered else { return }
                isPeeking = true
            }
        } else {
            guard isPeeking else { return }
            pendingTask = Task {
                try? await Task.sleep(for: .milliseconds(240))
                guard !Task.isCancelled, !edgeHovered, !panelHovered else { return }
                isPeeking = false
            }
        }
    }

    private func reset() {
        pendingTask?.cancel()
        pendingTask = nil
        edgeHovered = false
        panelHovered = false
        isPeeking = false
    }
}
