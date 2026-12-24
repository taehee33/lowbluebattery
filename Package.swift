// swift-tools-version:5.10
import PackageDescription

let package = Package(
    name: "lowbluebattery",
    platforms: [.macOS(.v14)],
    targets: [
        .target(name: "BatteryCore"),
        .executableTarget(name: "lowbluebattery", dependencies: ["BatteryCore"]),
        // 위젯은 앱 확장이라 일반 main 대신 NSExtensionMain에서 시작한다.
        .executableTarget(
            name: "lowbluebatteryWidget",
            dependencies: ["BatteryCore"],
            swiftSettings: [.unsafeFlags(["-application-extension"])],
            linkerSettings: [.unsafeFlags(["-Xlinker", "-e", "-Xlinker", "_NSExtensionMain", "-Xlinker", "-application_extension"])]
        ),
        .testTarget(name: "BatteryCoreTests", dependencies: ["BatteryCore"]),
    ]
)
