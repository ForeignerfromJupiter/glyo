// swift-tools-version: 6.0
import PackageDescription
let package = Package(name: "scrollstage", platforms: [.macOS("15.0")],
    dependencies: [.package(path: "../../../Packages/GlyoKit")],
    targets: [.executableTarget(name: "scrollstage", dependencies: [
        .product(name: "ScrollEngine", package: "GlyoKit"), .product(name: "GlyoModel", package: "GlyoKit"),
        .product(name: "GestureEmulation", package: "GlyoKit")], swiftSettings: [.swiftLanguageMode(.v5)])])
