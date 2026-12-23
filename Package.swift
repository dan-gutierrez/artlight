// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "ArtLight",
    platforms: [.macOS(.v14), .iOS(.v16), .tvOS(.v16)],
    products: [
        .library(name: "ArtLight", targets: ["ArtLight"]),
        .executable(name: "FixtureWriter", targets: ["FixtureWriter"]),
    ],
    targets: [
        .target(name: "ArtLight"),
        .executableTarget(name: "FixtureWriter", dependencies: ["ArtLight"]),
        .testTarget(name: "ArtLightTests", dependencies: ["ArtLight"]),
    ]
)
