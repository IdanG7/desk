// swift-tools-version:6.2
import PackageDescription

let package = Package(
    name: "desk",
    platforms: [.macOS(.v26)],
    dependencies: [
        .package(url: "https://github.com/migueldeicaza/SwiftTerm", exact: "1.99.6"),
    ],
    targets: [
        // Platform-independent logic: models, persistence, geometry, validation.
        // No AppKit UI here so everything in it is unit-testable.
        .target(name: "DeskCore"),
        // The application: AppKit desktop engine, SwiftUI widget content.
        .executableTarget(
            name: "desk",
            dependencies: ["DeskCore", .product(name: "SwiftTerm", package: "SwiftTerm")]),
        .testTarget(name: "DeskCoreTests", dependencies: ["DeskCore"]),
    ]
)
