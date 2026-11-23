// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "Pognali",
    platforms: [.macOS(.v14)],
    products: [.executable(name: "Pognali", targets: ["Pognali"])],
    targets: [.executableTarget(name: "Pognali")]
)
