// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "ClearPower",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "ClearPower", targets: ["ClearPowerApp"]),
        .executable(name: "clearpower-helper", targets: ["ClearPowerHelper"]),
    ],
    targets: [
        .target(name: "ClearPowerCore"),
        .target(
            name: "CSupport",
            cSettings: [.unsafeFlags(["-fobjc-arc"])],
            linkerSettings: [
                .linkedFramework("Foundation"),
                .linkedFramework("IOKit"),
                .linkedFramework("CoreFoundation"),
                .linkedFramework("CoreGraphics"),
            ]),
        .target(name: "ClearPowerIPC"),
        .target(name: "MacBackend", dependencies: ["ClearPowerCore", "CSupport"]),
        .executableTarget(
            name: "ClearPowerHelper",
            dependencies: ["ClearPowerCore", "CSupport", "ClearPowerIPC", "MacBackend"]),
        .executableTarget(
            name: "ClearPowerApp",
            dependencies: ["ClearPowerCore", "MacBackend", "ClearPowerIPC"]),
        .testTarget(name: "MacBackendTests", dependencies: ["MacBackend", "ClearPowerCore"]),
        .testTarget(name: "ClearPowerAppTests", dependencies: ["ClearPowerApp"]),
        .testTarget(
            name: "ClearPowerCoreTests",
            dependencies: ["ClearPowerCore"],
            resources: [.copy("Fixtures")]),
    ],
    swiftLanguageVersions: [.v5]
)
