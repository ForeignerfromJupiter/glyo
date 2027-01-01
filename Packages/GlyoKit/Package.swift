// swift-tools-version: 6.0
// GlyoKit: all of Glyo's logic, one module per responsibility (see docs/ARCHITECTURE.md).
import PackageDescription

let package = Package(
    name: "GlyoKit",
    platforms: [.macOS(.v14)],
    products: [
        .library(name: "GlyoModel", targets: ["GlyoModel"]),
        .library(name: "HIDPP", targets: ["HIDPP"]),
        .library(name: "DeviceDatabase", targets: ["DeviceDatabase"]),
        .library(name: "DeviceKit", targets: ["DeviceKit"]),
        .library(name: "ScrollEngine", targets: ["ScrollEngine"]),
        .library(name: "ActionEngine", targets: ["ActionEngine"]),
        .library(name: "GestureEmulation", targets: ["GestureEmulation"]),
        .library(name: "Profiles", targets: ["Profiles"]),
        .library(name: "InputCore", targets: ["InputCore"]),
        .library(name: "WindowLogic", targets: ["WindowLogic"]),
        .library(name: "PointerEffects", targets: ["PointerEffects"]),
    ],
    targets: [
        // Shared value types. Depends on nothing.
        .target(name: "GlyoModel"),
        // Lock-free atomics for the real-time thread (C, because Synchronization.Atomic needs macOS 15).
        .target(
            name: "GlyoRTSupport",
            linkerSettings: [.linkedFramework("CoreGraphics"), .linkedFramework("IOKit")]
        ),

        .target(name: "HIDPP", dependencies: ["GlyoModel"]),
        .target(
            name: "DeviceDatabase",
            dependencies: ["GlyoModel"],
            resources: [.copy("Resources/devices"), .copy("Resources/templates"), .copy("Resources/vendors"), .copy("Resources/device.schema.json")]
        ),
        .target(name: "DeviceKit", dependencies: ["GlyoModel", "DeviceDatabase", "HIDPP"]),
        .target(name: "ScrollEngine", dependencies: ["GlyoModel"]),
        .target(name: "ActionEngine", dependencies: ["GlyoModel", "GestureEmulation"]),
        .target(name: "GestureEmulation", dependencies: ["GlyoModel"], resources: [.copy("Resources/pointers")]),
        .target(name: "Profiles", dependencies: ["GlyoModel", "DeviceDatabase"]),
        .target(
            name: "InputCore",
            dependencies: ["GlyoModel", "GlyoRTSupport", "ScrollEngine", "ActionEngine", "GestureEmulation"]
        ),
        // How the light around the pointer moves: plain values, no drawing.
        .target(name: "PointerEffects", dependencies: ["GlyoModel"]),
        // What the main window says and where it draws it: plain values, no views.
        .target(name: "WindowLogic", dependencies: ["GlyoModel", "DeviceDatabase", "DeviceKit", "HIDPP", "Profiles"]),

        .testTarget(name: "GlyoModelTests", dependencies: ["GlyoModel"]),
        .testTarget(name: "HIDPPTests", dependencies: ["HIDPP"]),
        .testTarget(name: "DeviceDatabaseTests", dependencies: ["DeviceDatabase"], resources: [.copy("Fixtures")]),
        .testTarget(name: "DeviceKitTests", dependencies: ["DeviceKit", "DeviceDatabase", "HIDPP", "GlyoModel"], resources: [.copy("Fixtures")]),
        .testTarget(name: "ScrollEngineTests", dependencies: ["ScrollEngine"]),
        .testTarget(name: "ActionEngineTests", dependencies: ["ActionEngine"]),
        .testTarget(name: "GestureEmulationTests", dependencies: ["GestureEmulation", "GlyoModel"]),
        .testTarget(name: "ProfilesTests", dependencies: ["Profiles", "GlyoModel"]),
        .testTarget(name: "InputCoreTests", dependencies: ["InputCore", "GlyoModel"]),
        .testTarget(name: "PointerEffectsTests", dependencies: ["PointerEffects", "GlyoModel"]),
        .testTarget(name: "WindowLogicTests", dependencies: ["WindowLogic", "GlyoModel", "DeviceDatabase", "DeviceKit"], resources: [.copy("Fixtures")]),
    ]
)
