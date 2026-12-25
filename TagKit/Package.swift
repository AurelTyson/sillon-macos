// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "TagKit",
    platforms: [.macOS(.v26)],
    products: [
        .library(name: "TagKit", targets: ["TagKit"])
    ],
    targets: [
        .target(name: "TagKit"),
        // Petit outil en ligne de commande, pour confronter TagKit à d'autres logiciels.
        .executableTarget(name: "tagtool", dependencies: ["TagKit"]),
        .testTarget(name: "TagKitTests", dependencies: ["TagKit"], resources: [.copy("Fixtures")]),
    ]
)
