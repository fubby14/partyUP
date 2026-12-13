// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "PartyUp",
    platforms: [.macOS(.v14)],
    targets: [
        .executableTarget(name: "PartyUp", resources: [.copy("SRD"), .copy("Brand")]),
        .testTarget(name: "PartyUpTests", dependencies: ["PartyUp"])
    ]
)
