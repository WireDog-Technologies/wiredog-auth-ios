// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "WAuthCore",
    platforms: [.iOS(.v17), .macOS(.v14)],
    products: [.library(name: "WAuthCore", targets: ["WAuthCore"])],
    dependencies: [
        // Argon2id (libsodium, ISC). Pinned exactly.
        .package(url: "https://github.com/jedisct1/swift-sodium.git", exact: "0.12.0"),
    ],
    targets: [
        .target(name: "WAuthCore", dependencies: [.product(name: "Clibsodium", package: "swift-sodium")],
                resources: [.copy("Resources/sites.json")]),
        .testTarget(name: "WAuthCoreTests", dependencies: ["WAuthCore"], resources: [.copy("Fixtures")]),
    ]
)
