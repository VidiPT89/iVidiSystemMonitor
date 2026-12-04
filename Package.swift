// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "iSystemMonitor",
    platforms: [.macOS(.v14)],
    products: [.executable(name: "iSystemMonitor", targets: ["iSystemMonitor"])],
    targets: [
        .executableTarget(name: "iSystemMonitor", resources: [.copy("Resources/BrandIcon.png")], linkerSettings: [.linkedFramework("IOKit")]),
        .testTarget(name: "iSystemMonitorTests", dependencies: ["iSystemMonitor"])
    ]
)
