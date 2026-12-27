// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "OnTime",
    platforms: [.macOS(.v13)],
    products: [.executable(name: "OnTime", targets: ["OnTime"])],
    targets: [
        .target(name: "OnTimeCore", linkerSettings: [
            .linkedFramework("Combine"), .linkedFramework("UserNotifications")
        ]),
        .executableTarget(name: "OnTime", dependencies: ["OnTimeCore"], linkerSettings: [
            .linkedFramework("SwiftUI"), .linkedFramework("AppKit"),
            .linkedFramework("UserNotifications"), .linkedFramework("ServiceManagement"),
            .linkedFramework("CoreServices")
        ]),
        .testTarget(name: "OnTimeCoreTests", dependencies: ["OnTimeCore"])
    ]
)
