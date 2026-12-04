// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "iVidiSystemMonitor",
    platforms: [.macOS(.v14)],
    products: [.executable(name: "iVidiSystemMonitor", targets: ["iVidiSystemMonitor"])],
    targets: [
        .executableTarget(name: "iVidiSystemMonitor", resources: [.copy("Resources/BrandIcon.png")], linkerSettings: [.linkedFramework("IOKit")]),
        .testTarget(name: "iVidiSystemMonitorTests", dependencies: ["iVidiSystemMonitor"])
    ]
)
