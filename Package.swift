// swift-tools-version: 6.2
import PackageDescription

/// A warning fails the build, here as in CI: fix it where it shows up (AGENTS.md).
let strict: [SwiftSetting] = [.treatAllWarnings(as: .error)]

let package = Package(
    name: "ytms",
    platforms: [
        .macOS(.v15)
    ],
    targets: [
        // Everything that talks to YouTube Music. No UI, so `swift test` runs without the app.
        .target(name: "YTMKit", resources: [.copy("Resources/ejs")], swiftSettings: strict),
        // What the app and its desktop widgets share: the snapshot it writes for them, their buttons' intents.
        .target(name: "WidgetShared", swiftSettings: strict),
        .executableTarget(
            name: "ytms",
            dependencies: ["YTMKit", "WidgetShared"],
            swiftSettings: strict
        ),
        // The desktop widgets: package.sh wraps the binary as Contents/PlugIns/ytmsWidgets.appex. An app
        // extension starts in Foundation's NSExtensionMain, as Xcode links one (its LD_ENTRY_POINT).
        .executableTarget(
            name: "ytmsWidgets",
            dependencies: ["WidgetShared"],
            swiftSettings: strict,
            linkerSettings: [.unsafeFlags(["-Xlinker", "-e", "-Xlinker", "_NSExtensionMain"])]
        ),
        // What several test targets use: seeded cases for the fuzz tests, and a pretend YouTube Music.
        .target(name: "TestSupport", path: "Tests/TestSupport", swiftSettings: strict),
        .testTarget(
            name: "ytmsTests",
            dependencies: ["ytms", "YTMKit", "WidgetShared", "TestSupport"],
            swiftSettings: strict
        ),
        // The real window on a made-up library, in a process of its own: it answers every request in it.
        .testTarget(
            name: "ytmsUITests",
            dependencies: ["ytms", "YTMKit", "TestSupport"],
            exclude: ["Outlines"],
            swiftSettings: strict
        ),
        // The packaged app, launched and asked from outside: only by scripts/e2e.sh, skipped in a plain `swift test`.
        .testTarget(name: "ytmsE2ETests", dependencies: ["TestSupport"], swiftSettings: strict),
        .testTarget(
            name: "YTMKitTests",
            dependencies: ["YTMKit", "TestSupport"],
            resources: [.copy("Fixtures")],
            swiftSettings: strict
        )
    ]
)
