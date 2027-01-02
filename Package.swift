// swift-tools-version: 6.2

import PackageDescription

let package = Package(
    name: "Rotary",
    platforms: [
        .macOS(.v26),
    ],
    products: [
        .library(name: "MenuBarUI", targets: ["MenuBarUI"]),
        .executable(name: "Rotary", targets: ["Rotary"]),
    ],
    targets: [
        // Only the two BarKit modules in use. This checkout builds offline.
        .target(
            name: "BarKit",
            path: "Vendor/BarKit/Sources/BarKit",
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("ServiceManagement"),
                .linkedFramework("SwiftUI"),
            ]
        ),
        .target(
            name: "BarKitDevices",
            dependencies: ["BarKit"],
            path: "Vendor/BarKit/Sources/BarKitDevices",
            linkerSettings: [
                .linkedFramework("CoreText"),
                .linkedFramework("Metal"),
                .linkedFramework("MetalKit"),
                .linkedFramework("QuartzCore"),
                .linkedFramework("SwiftUI"),
            ]
        ),
        // Keep the existing MenuBarUI API for callers.
        .target(
            name: "MenuBarUI",
            dependencies: ["BarKit"],
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("ServiceManagement"),
                .linkedFramework("SwiftUI"),
            ]
        ),
        // POP Phone logic: detection, button capture, keybind. UI-independent.
        .target(
            name: "RotaryCore",
            exclude: ["Radio/Sounds/SOURCES.md"],
            // In the code itself, so that there is no file to look for.
            resources: ["handheld", "field-radio", "crackly"].flatMap { radio in
                ["squeeze", "let-go"].map { .embedInCode("Radio/Sounds/\(radio)-\($0).wav") }
            },
            linkerSettings: [
                .linkedFramework("IOKit"),
                .linkedFramework("CoreAudio"),
                .linkedFramework("AVFoundation"),
                .linkedFramework("Accelerate"),
            ]
        ),
        // The devices Rotary shows in 3D, described for BarKit's device stage.
        .target(
            name: "RotaryDevices",
            dependencies: ["BarKitDevices"]
        ),
        // Every Rotary view and the observable model. A library so tests and
        // previews share it without touching the app target.
        .target(
            name: "RotaryUI",
            dependencies: [
                "MenuBarUI", "RotaryCore", "RotaryDevices",
                "BarKit",
                "BarKitDevices",
            ],
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("SwiftUI"),
            ]
        ),
        // The menu-bar app: the scene and the application delegate only.
        .executableTarget(
            name: "Rotary",
            dependencies: ["BarKit", "MenuBarUI", "RotaryCore", "RotaryUI"]
        ),
        // Renders the menu's preview states to PNGs offscreen, so the UI can be
        // screenshotted headlessly. Mirrors Latte's RenderPreviews tool.
        .executableTarget(
            name: "RenderPreviews",
            dependencies: ["RotaryUI", "BarKit"],
            path: "Tools/RenderPreviews"
        ),
        // Rotary with pretend devices, as an app of its own, for looking at it
        // with nothing plugged in. It also has the guided test for a real Ting.
        .executableTarget(
            name: "RotaryPreview",
            dependencies: [
                "MenuBarUI", "RotaryCore", "RotaryDevices", "RotaryUI",
                "BarKit",
                "BarKitDevices",
            ],
            path: "Tools/RotaryPreview"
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
            name: "RotaryDevicesTests",
            dependencies: ["RotaryDevices"]
        ),
        .testTarget(
            name: "RotaryUITests",
            dependencies: ["RotaryUI"]
        ),
        .testTarget(
            name: "RotaryPreviewTests",
            dependencies: ["RotaryPreview"]
        ),
    ],
    swiftLanguageModes: [.v6]
)
