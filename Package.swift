// swift-tools-version: 6.2

import PackageDescription

let package = Package(
    name: "Rotary",
    platforms: [
        .macOS(.v26),
    ],
    products: [
        // The reusable menu-bar design system, kept as its own product so it can
        // be extracted to a shared package later without a source move.
        .library(name: "MenuBarUI", targets: ["MenuBarUI"]),
        .executable(name: "Rotary", targets: ["Rotary"]),
    ],
    targets: [
        // The reusable menu-bar design system: tokens (MenuTheme) and the
        // generic, composable components. No Rotary specifics.
        .target(
            name: "MenuBarUI",
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("ServiceManagement"),
                .linkedFramework("SwiftUI"),
            ]
        ),
        // POP Phone logic: detection, button capture, keybind. UI-independent.
        .target(
            name: "RotaryCore",
            linkerSettings: [
                .linkedFramework("IOKit"),
                .linkedFramework("CoreAudio"),
                .linkedFramework("AVFoundation"),
                .linkedFramework("Accelerate"),
            ]
        ),
        // Every Rotary view and the observable model. A library so tests and
        // previews share it without touching the app target.
        .target(
            name: "RotaryUI",
            dependencies: ["MenuBarUI", "RotaryCore"],
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("SwiftUI"),
            ]
        ),
        // The menu-bar app: the scene and the application delegate only.
        .executableTarget(
            name: "Rotary",
            dependencies: ["RotaryUI"]
        ),
        // Renders the menu's preview states to PNGs offscreen, so the UI can be
        // screenshotted headlessly. Mirrors Latte's RenderPreviews tool.
        .executableTarget(
            name: "RenderPreviews",
            dependencies: ["RotaryUI"],
            path: "Tools/RenderPreviews"
        ),
        .testTarget(
            name: "MenuBarUITests",
            dependencies: ["MenuBarUI"]
        ),
        .testTarget(
            name: "RotaryCoreTests",
            dependencies: ["RotaryCore"]
        ),
        .testTarget(
            name: "RotaryUITests",
            dependencies: ["RotaryUI"]
        ),
    ],
    swiftLanguageModes: [.v6]
)
