// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "MorrowReader",
    platforms: [.macOS(.v15)],
    targets: [
        .executableTarget(name: "MorrowReader", resources: [.process("Resources")]),
        .testTarget(name: "MorrowReaderTests", dependencies: ["MorrowReader"]),
    ]
)
