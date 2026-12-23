// swift-tools-version:5.10
import PackageDescription

let package = Package(
    name: "Podpravka",
    platforms: [.macOS(.v14)],
    targets: [
        .executableTarget(name: "Podpravka", path: "Sources/Podpravka"),
        .testTarget(name: "PodpravkaTests", dependencies: ["Podpravka"], path: "Tests/PodpravkaTests"),
    ]
)
