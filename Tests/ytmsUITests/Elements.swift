import AppKit
import Testing
@testable import ytms

/// What the window says is in it, to VoiceOver as to these tests: every button, heading and row, as people meet them.
@MainActor struct Element {
    let object: NSObject

    var role: String { string(#selector(NSAccessibilityProtocol.accessibilityRole)).replacing("AX", with: "") }
    /// Its name, whichever way it's given: the control's own, its title's, or a field's placeholder.
    var label: String {
        let title = ask(#selector(NSAccessibilityProtocol.accessibilityTitleUIElement)) as? NSObject
        return [string(#selector(NSAccessibilityProtocol.accessibilityLabel)),
                string(#selector(NSAccessibilityProtocol.accessibilityTitle)),
                title.map { Element(object: $0).value } ?? "",
                string(#selector(NSAccessibilityProtocol.accessibilityPlaceholderValue))].first { !$0.isEmpty } ?? ""
    }
    var frame: NSRect { (object as? any NSAccessibilityElementProtocol)?.accessibilityFrame() ?? .zero }
    var value: String { ask(#selector(NSAccessibilityProtocol.accessibilityValue)).map { "\($0)" } ?? "" }
    var children: [Element] {
        let inOrder = ask(#selector(NSAccessibilityProtocol.accessibilityChildrenInNavigationOrder)) as? [NSObject]
        let children = inOrder ?? ask(#selector(NSAccessibilityProtocol.accessibilityChildren)) as? [NSObject]
        return (children ?? []).map(Element.init)
    }
    /// It, then everything in it, in the order VoiceOver reads it.
    var all: [Element] { [self] + children.flatMap { $0.all } }

    /// As a click would.
    func press() {
        _ = object.perform(#selector(NSAccessibilityProtocol.accessibilityPerformPress))
    }

    private static let controls: Set = ["Button", "CheckBox", "PopUpButton", "RadioButton", "Slider", "TextField", "Link"]

    /// One line for each thing with something to say, under what it's in. A control with no name says so: VoiceOver
    /// can't tell what it does.
    func outline(depth: Int = 0) -> [String] {
        guard role != "ScrollBar", role != "ValueIndicator" else { return [] }   // a slider's knob, on macOS 26 alone
        let isControl = Self.controls.contains(role)
        let name = label.isEmpty ? (isControl ? "(no name)" : nil) : "\"\(label)\""
        // A group's value is the part of it that's picked: an object, and a line of its own.
        let says = [name, value.isEmpty || role.hasSuffix("Group") ? nil : "= \(value)"].compactMap(\.self)
        // In its own process a SwiftUI Menu tells its name on macOS 26, and on 27 mostly doesn't.
        let line = role == "MenuButton" ? role : says.isEmpty ? nil
            : String(([role] + says).joined(separator: " ").replacing("\n", with: " ").prefix(120))
        guard let line else { return children.flatMap { $0.outline(depth: depth) } }
        return [String(repeating: "  ", count: depth) + line] + children.flatMap { $0.outline(depth: depth + 1) }
    }

    /// The first control by that name, or that starts with it.
    func control(_ name: String, sourceLocation: SourceLocation = #_sourceLocation) throws -> Element {
        let controls = all.filter { Self.controls.contains($0.role) }
        return try #require(controls.first { $0.label == name } ?? controls.first { $0.label.hasPrefix(name) },
                            "there's no \(name): \(controls.map { $0.label })", sourceLocation: sourceLocation)
    }

    private func ask(_ question: Selector) -> Any? {
        object.responds(to: question) ? object.perform(question)?.takeUnretainedValue() : nil
    }
    private func string(_ question: Selector) -> String { ask(question) as? String ?? "" }
}

extension TestWindow {
    /// SwiftUI makes its elements only once something asks, as VoiceOver does when it starts.
    private static let listening: Void = {
        _ = NSApplication.shared.perform(NSSelectorFromString("accessibilitySetValue:forAttribute:"),
                                         with: NSNumber(value: true), with: "AXEnhancedUserInterface")
    }()

    /// Everything in the window. Asked from the top each time: a part of it only has elements once the window has.
    var elements: Element {
        get async throws {
            Self.listening
            let window = Element(object: window.contentView!)
            _ = window.all.count
            try await settle()
            return window
        }
    }
    /// What's on the page, without the bar and the sidebar.
    var pageElements: Element {
        get async throws {
            _ = try await elements
            return Element(object: try #require(page))
        }
    }

    /// Clicks a control by its name, and waits for what it does.
    func press(_ name: String, sourceLocation: SourceLocation = #_sourceLocation) async throws {
        try await elements.control(name, sourceLocation: sourceLocation).press()
        try await settle()
    }

    /// The same, on a page it goes to first.
    func press(_ name: String, on page: String, sourceLocation: SourceLocation = #_sourceLocation) async throws {
        try await open(page)
        try await pageElements.control(name, sourceLocation: sourceLocation).press()
        try await settle()
    }

    /// The page's own heading.
    var title: String {
        get async throws { try await pageElements.all.first { $0.role == "Heading" }?.label ?? "" }
    }
}
