// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "LockCore",
    platforms: [.iOS(.v17), .macOS(.v14)],
    products: [.library(name: "LockCore", type: .static, targets: ["LockCore"])],
    targets: [
        .target(name: "LockCore"),
        .testTarget(name: "LockCoreTests", dependencies: ["LockCore"]),
    ]
)
