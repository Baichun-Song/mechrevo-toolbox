// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "MechrevoToolbox",
    platforms: [.macOS(.v13)],
    products: [
        .executable(name: "MechrevoToolbox", targets: ["MechrevoToolbox"]),
        .executable(name: "mrctl", targets: ["mrctl"]),
    ],
    targets: [
        .target(
            name: "MechrevoKit",
            linkerSettings: [.linkedFramework("IOKit"), .linkedFramework("CoreBluetooth")]
        ),
        .executableTarget(
            name: "MechrevoToolbox",
            dependencies: ["MechrevoKit"]
        ),
        .executableTarget(
            name: "mrctl",
            dependencies: ["MechrevoKit"]
        ),
    ]
)
