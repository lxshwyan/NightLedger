// swift-tools-version: 5.9
import PackageDescription
let package = Package(name: "NightLedger", platforms: [.macOS(.v14)], targets: [
    .target(name: "LedgerCore"), .executableTarget(name: "NightLedger", dependencies: ["LedgerCore"]),
    .testTarget(name: "LedgerCoreTests", dependencies: ["LedgerCore"])
])
