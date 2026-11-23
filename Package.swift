// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "Pognali",
    platforms: [.macOS(.v14)],
    products: [.executable(name: "Pognali", targets: ["Pognali"])],
    targets: [
        .target(name: "ChessCore"),
        .executableTarget(name: "Pognali", dependencies: ["ChessCore"]),
        .testTarget(name: "ChessCoreTests", dependencies: ["ChessCore"]),
        .testTarget(name: "PognaliTests", dependencies: ["Pognali", "ChessCore"], resources: [.copy("Fixtures")])
    ]
)
