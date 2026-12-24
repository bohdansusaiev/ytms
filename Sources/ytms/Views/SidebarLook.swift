import SwiftUI

/// The sidebar's ground. On macOS 27 it's glass from the window's top to its bottom, the page still going by under it,
/// with a line where the page begins, as the system's own sidebars are; before that, and while it peeks out over the
/// page, a panel floating just inside the window's edges.
struct SidebarSurface: ViewModifier {
    let floats: Bool
    @AppStorage("liquidGlass") private var liquidGlass = true
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    func body(content: Content) -> some View {
        if floats {
            content.modifier(PlayerSurface(cornerRadius: WindowChrome.sidebarCornerRadius))
        } else if #available(macOS 26, *), liquidGlass, !reduceTransparency {
            content.background { Color.clear.glassEffect(.regular, in: .rect) }   // its own edge is the line
        } else {
            content.background(.windowBackground)
                .overlay(alignment: .trailing) { Rectangle().fill(.separator).frame(width: 1) }
        }
    }
}

/// A sidebar row's measures at the size chosen in System Settings › Appearance › Sidebar icon size, as the system's own
/// sidebars have them, 2 pt between rows counted in.
struct SidebarRowMetrics {
    let height: CGFloat, text: CGFloat, icon: CGFloat, iconWidth: CGFloat

    init(_ size: SidebarRowSize) {
        (height, text, icon, iconWidth) = switch size {
        case .small: (22, 11, 13, 16)
        case .large: (38, 15, 18, 24)
        default: (30, 13, 15, 20)
        }
    }
}

/// A sidebar row's icon, in the accent; grey while another window is in use, as the system's go.
struct SidebarIcon: View {
    let name: String
    /// On the accent, while songs are dragged over the row.
    var isOnAccent = false
    @Environment(\.sidebarRowSize) private var rowSize
    @Environment(\.appearsActive) private var appearsActive

    var body: some View {
        let metrics = SidebarRowMetrics(rowSize)
        Image(systemName: name)
            .font(.system(size: metrics.icon))
            .foregroundStyle(isOnAccent ? AnyShapeStyle(.white) : appearsActive ? AnyShapeStyle(.tint)
                             : AnyShapeStyle(.tertiary))
            .frame(width: metrics.iconWidth)
            .accessibilityHidden(true)
    }
}

/// The sidebar goes as the window gets too narrow for it and the page, and is back once there's room, as Mail's
/// does. Asked for while it's narrow, it widens the window.
struct SidebarFitsWindow: ViewModifier {
    /// The narrowest window with room for the sidebar, and without it: the top bar has as much either way.
    static let roomForSidebar: CGFloat = 980
    static let minWindowWidth: CGFloat = 880

    let windowWidth: CGFloat
    @Binding var showsSidebar: Bool
    /// Hidden by the window, not by the person: it comes back on its own.
    @State private var wentForRoom = false

    private var isNarrow: Bool { windowWidth < Self.roomForSidebar }

    func body(content: Content) -> some View {
        content
            .onChange(of: isNarrow, initial: true) {
                if isNarrow, showsSidebar {
                    wentForRoom = true
                    showsSidebar = false
                } else if !isNarrow, wentForRoom {
                    wentForRoom = false
                    showsSidebar = true
                }
            }
            .onChange(of: showsSidebar) {
                guard showsSidebar else { return }
                wentForRoom = false
                if isNarrow { MainWindow.widen(to: Self.roomForSidebar) }
            }
    }
}
