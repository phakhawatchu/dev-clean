// swift-tools-version: 6.0
import PackageDescription
let package = Package(
    name: "DevClean", platforms: [.macOS(.v14)],
    targets: [.executableTarget(name: "DevClean"),
              .testTarget(name: "DevCleanTests", dependencies: ["DevClean"])])
