// swift-tools-version: 6.0
// GlideKit: all of Glide's logic, one module per responsibility (see docs/ARCHITECTURE.md).
import PackageDescription

let package = Package(
    name: "GlideKit",
    platforms: [.macOS(.v14)],
    products: [
        .library(name: "GlideModel", targets: ["GlideModel"]),
        .library(name: "HIDPP", targets: ["HIDPP"]),
        .library(name: "DeviceDatabase", targets: ["DeviceDatabase"]),
        .library(name: "DeviceKit", targets: ["DeviceKit"]),
        .library(name: "ScrollEngine", targets: ["ScrollEngine"]),
        .library(name: "ActionEngine", targets: ["ActionEngine"]),
        .library(name: "GestureEmulation", targets: ["GestureEmulation"]),
        .library(name: "Profiles", targets: ["Profiles"]),
        .library(name: "InputCore", targets: ["InputCore"]),
    ],
    targets: [
        // Shared value types. Depends on nothing.
        .target(name: "GlideModel"),
        // Lock-free atomics for the real-time thread (C, because Synchronization.Atomic needs macOS 15).
        .target(
            name: "GlideRTSupport",
            linkerSettings: [.linkedFramework("CoreGraphics"), .linkedFramework("IOKit")]
        ),

        .target(name: "HIDPP", dependencies: ["GlideModel"]),
        .target(
            name: "DeviceDatabase",
            dependencies: ["GlideModel"],
            resources: [.copy("Resources/devices"), .copy("Resources/templates"), .copy("Resources/vendors"), .copy("Resources/device.schema.json")]
        ),
        .target(name: "DeviceKit", dependencies: ["GlideModel", "DeviceDatabase", "HIDPP"]),
        .target(name: "ScrollEngine", dependencies: ["GlideModel"]),
        .target(name: "ActionEngine", dependencies: ["GlideModel", "GestureEmulation"]),
        .target(name: "GestureEmulation", dependencies: ["GlideModel"]),
        .target(name: "Profiles", dependencies: ["GlideModel", "DeviceDatabase"]),
        .target(
            name: "InputCore",
            dependencies: ["GlideModel", "GlideRTSupport", "ScrollEngine", "ActionEngine", "GestureEmulation"]
        ),

        .testTarget(name: "GlideModelTests", dependencies: ["GlideModel"]),
        .testTarget(name: "HIDPPTests", dependencies: ["HIDPP"]),
        .testTarget(name: "DeviceDatabaseTests", dependencies: ["DeviceDatabase"], resources: [.copy("Fixtures")]),
        .testTarget(name: "DeviceKitTests", dependencies: ["DeviceKit", "DeviceDatabase", "HIDPP", "GlideModel"], resources: [.copy("Fixtures")]),
        .testTarget(name: "ScrollEngineTests", dependencies: ["ScrollEngine"]),
        .testTarget(name: "ActionEngineTests", dependencies: ["ActionEngine"]),
        .testTarget(name: "GestureEmulationTests", dependencies: ["GestureEmulation"]),
        .testTarget(name: "ProfilesTests", dependencies: ["Profiles", "GlideModel"]),
        .testTarget(name: "InputCoreTests", dependencies: ["InputCore", "GlideModel"]),
    ]
)
