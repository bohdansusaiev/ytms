import SwiftUI

/// Where the player sits in the main window (Settings › Appearance › Style).
enum PlayerStyle: String, CaseIterable, Identifiable {
    case toolbar, bar, sidebar
    var id: Self { self }
    var title: LocalizedStringResource {
        switch self {
        case .toolbar: "Toolbar"
        case .bar: "Floating bar"
        case .sidebar: "Sidebar"
        }
    }
}

enum AppearanceMode: String, CaseIterable, Identifiable {
    case automatic, light, dark
    var id: Self { self }
    /// Nil follows the system.
    var nsAppearance: NSAppearance? {
        switch self {
        case .automatic: nil
        case .light: NSAppearance(named: .aqua)
        case .dark: NSAppearance(named: .darkAqua)
        }
    }
}

/// Whether the Mac's accent is Multicolor, kept up to date: System Settings can change it while ytms runs.
@MainActor @Observable final class MacAccent {
    static let shared = MacAccent()
    private(set) var isMulticolor = MacAccent.read()

    private init() {
        // AppKit posts this for applyToAppKit's own change too; only the Mac's is news.
        NotificationCenter.default.addObserver(forName: NSColor.systemColorsDidChangeNotification, object: nil,
                                               queue: .main) { _ in
            MainActor.assumeIsolated { MacAccent.shared.update() }
        }
    }

    private func update() {
        let now = Self.read()
        guard now != isMulticolor else { return }
        isMulticolor = now
        (UserDefaults.standard.string(forKey: "accent").flatMap(AccentChoice.init) ?? .red).applyToAppKit()
    }

    /// Multicolor is no `AppleAccentColor` in the global domain (AppKit then reports no user accent,
    /// -2); a color stores its number, -1 for Graphite to 6 for Pink. Read from the global domain so
    /// our own per-app `AppleAccentColor` override doesn't mask the system setting.
    private static func read() -> Bool {
        UserDefaults.standard.persistentDomain(forName: UserDefaults.globalDomain)?["AppleAccentColor"] == nil
    }
}

/// Accent: red by default, as in the design; the Mac's own, or another system color.
enum AccentChoice: String, CaseIterable, Identifiable {
    case system, red, orange, green, blue, purple, graphite
    var id: Self { self }
    var color: Color? {
        switch self {
        case .system: nil
        case .red: .red
        case .orange: .orange
        case .green: .green
        case .blue: .blue
        case .purple: .purple
        case .graphite: .gray
        }
    }

    /// What ytms tints with: the choice's color, or nil to follow the Mac's accent. With Multicolor
    /// the Mac leaves the accent to each app, and ytms's own is red.
    @MainActor var tint: Color? { tint(macIsMulticolor: MacAccent.shared.isMulticolor) }

    func tint(macIsMulticolor: Bool) -> Color? {
        self == .system && macIsMulticolor ? .red : color
    }

    /// macOS `AppleAccentColor` integer code for AppKit menus and native controls; nil follows macOS.
    @MainActor var appleAccentNumber: Int? {
        switch self {
        case .system: MacAccent.shared.isMulticolor ? 0 : nil
        case .red: 0
        case .orange: 1
        case .green: 3
        case .blue: 4
        case .purple: 5
        case .graphite: -1
        }
    }

    /// Writes the app-domain `AppleAccentColor` so AppKit menus and toolbars follow the chosen accent.
    @MainActor func applyToAppKit() {
        if let code = appleAccentNumber {
            UserDefaults.standard.set(code, forKey: "AppleAccentColor")
        } else {
            UserDefaults.standard.removeObject(forKey: "AppleAccentColor")
        }
        CFPreferencesAppSynchronize(kCFPreferencesCurrentApplication)
        guard NSApp != nil else { return }
        // AppKit reloads `AppleAccentColor` into `NSColor.controlAccentColor`, `NSMenu`, and `NSToolbar`
        // when `AppleAquaColorVariantChanged` arrives on the distributed notification center.
        DistributedNotificationCenter.default().postNotificationName(
            NSNotification.Name("AppleAquaColorVariantChanged"),
            object: nil, userInfo: nil, deliverImmediately: true
        )
        for window in NSApp?.windows ?? [] {
            window.toolbar?.validateVisibleItems()
            window.viewsNeedDisplay = true
        }
    }

    struct RGB: Sendable {
        let r: Double
        let g: Double
        let b: Double
    }

    /// Accent color adjusted in sRGB to meet WCAG AA (>= 4.5:1) contrast on active track rows.
    @MainActor func accessibleText(for scheme: ColorScheme) -> Color {
        let rgb = accessibleRGB(for: scheme)
        return Color(red: rgb.r, green: rgb.g, blue: rgb.b)
    }

    @MainActor func accessibleRGB(for scheme: ColorScheme) -> RGB {
        let surface = scheme == .dark ? RGB(r: 0.133, g: 0.133, b: 0.157) : RGB(r: 0.922, g: 0.922, b: 0.937)
        let base = resolvedRGB(for: scheme)
        if Self.contrastRatio(base, surface) >= 4.6 { return base }
        let target = scheme == .dark ? RGB(r: 1.0, g: 1.0, b: 1.0) : RGB(r: 0.0, g: 0.0, b: 0.0)
        var lo = 0.0
        var hi = 1.0
        for _ in 0..<18 {
            let mid = (lo + hi) / 2
            let candidate = RGB(
                r: base.r + (target.r - base.r) * mid,
                g: base.g + (target.g - base.g) * mid,
                b: base.b + (target.b - base.b) * mid
            )
            if Self.contrastRatio(candidate, surface) >= 4.6 { hi = mid } else { lo = mid }
        }
        return RGB(
            r: base.r + (target.r - base.r) * hi,
            g: base.g + (target.g - base.g) * hi,
            b: base.b + (target.b - base.b) * hi
        )
    }

    @MainActor private func resolvedRGB(for scheme: ColorScheme) -> RGB {
        let nsColor: NSColor = switch self {
        case .system: MacAccent.shared.isMulticolor ? .systemRed : .controlAccentColor
        case .red: .systemRed
        case .orange: .systemOrange
        case .green: .systemGreen
        case .blue: .systemBlue
        case .purple: .systemPurple
        case .graphite: .systemGray
        }
        let appearance = NSAppearance(named: scheme == .dark ? .darkAqua : .aqua)
        var resolved = nsColor
        appearance?.performAsCurrentDrawingAppearance {
            resolved = nsColor.usingColorSpace(.sRGB) ?? nsColor
        }
        let srgb = resolved.usingColorSpace(.sRGB) ?? NSColor(srgbRed: 0.9, green: 0.2, blue: 0.2, alpha: 1)
        return RGB(r: Double(srgb.redComponent), g: Double(srgb.greenComponent), b: Double(srgb.blueComponent))
    }

    static func contrastRatio(_ a: RGB, _ b: RGB) -> Double {
        let la = relativeLuminance(a)
        let lb = relativeLuminance(b)
        return (max(la, lb) + 0.05) / (min(la, lb) + 0.05)
    }

    private static func relativeLuminance(_ c: RGB) -> Double {
        func linear(_ v: Double) -> Double {
            v <= 0.03928 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * linear(c.r) + 0.7152 * linear(c.g) + 0.0722 * linear(c.b)
    }
}

extension CrossfadeSettings {
    private static let key = "crossfade"

    static var saved: CrossfadeSettings {
        UserDefaults.standard.data(forKey: key).flatMap { try? JSONDecoder().decode(Self.self, from: $0) } ?? .init()
    }

    func save() {
        UserDefaults.standard.set(try? JSONEncoder().encode(self), forKey: Self.key)
    }
}

/// Our own floating surfaces (player bar, sidebar card): Liquid Glass (on macOS 15, a material), or a
/// solid window-colored fill when it's switched off in Settings or Reduce Transparency is on.
struct PlayerSurface: ViewModifier {
    let cornerRadius: CGFloat
    @AppStorage("liquidGlass") private var liquidGlass = true
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius)
        let glass = liquidGlass && !reduceTransparency
        if #available(macOS 26, *), glass {
            content.glassEffect(.regular, in: shape)
        } else {
            content
                .background(glass ? AnyShapeStyle(.regularMaterial) : AnyShapeStyle(.windowBackground), in: shape)
                .overlay { shape.strokeBorder(.separator) }
                .shadow(color: .black.opacity(0.15), radius: 8, y: 2)
        }
    }
}

extension CrossfadeSettings {
    /// The length, 0 while crossfade is off: one value for a picker with Off among its lengths.
    var lengthOrOff: Double {
        get { enabled ? length : 0 }
        set {
            enabled = newValue > 0
            if newValue > 0 { length = newValue }
        }
    }
}
