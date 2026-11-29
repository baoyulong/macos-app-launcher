// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Launcher",
    platforms: [.macOS(.v14)],
    products: [.executable(name: "LauncherApp", targets: ["LauncherApp"])],
    targets: [
        .target(name: "LauncherCore"),
        .executableTarget(name: "LauncherApp", dependencies: ["LauncherCore"])
    ]
)
