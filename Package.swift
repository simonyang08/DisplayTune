// swift-tools-version: 6.0

import PackageDescription

let package = Package(
    name: "DisplayTune",
    platforms: [
        .macOS(.v13),
        .iOS(.v16),
    ],
    products: [
        .library(name: "DisplayTuneCore", targets: ["DisplayTuneCore"]),
        .library(
            name: "DisplayTuneCameraProtocol",
            targets: ["DisplayTuneCameraProtocol"]
        ),
        .executable(name: "DisplayTune", targets: ["DisplayTune"]),
        .executable(name: "DisplayTuneCoreChecks", targets: ["DisplayTuneCoreChecks"]),
        .executable(name: "DisplayTuneICCChecks", targets: ["DisplayTuneICCChecks"]),
        .executable(
            name: "DisplayTuneCameraChecks",
            targets: ["DisplayTuneCameraChecks"]
        )
    ],
    targets: [
        .target(
            name: "DisplayTuneCameraProtocol",
            path: "Sources/DisplayTuneCameraProtocol"
        ),
        .target(
            name: "DisplayTuneCore",
            path: "Sources/DisplayTuneCore"
        ),
        .target(
            name: "DisplayTuneColorProfiles",
            dependencies: ["DisplayTuneCameraProtocol"],
            path: "Sources/DisplayTuneColorProfiles"
        ),
        .executableTarget(
            name: "DisplayTune",
            dependencies: [
                "DisplayTuneCore",
                "DisplayTuneColorProfiles",
                "DisplayTuneCameraProtocol",
            ],
            path: "Sources/DisplayTune"
        ),
        .executableTarget(
            name: "DisplayTuneCoreChecks",
            dependencies: ["DisplayTuneCore"],
            path: "Sources/DisplayTuneCoreChecks"
        ),
        .executableTarget(
            name: "DisplayTuneICCChecks",
            dependencies: ["DisplayTuneColorProfiles"],
            path: "Sources/DisplayTuneICCChecks"
        ),
        .executableTarget(
            name: "DisplayTuneCameraChecks",
            dependencies: ["DisplayTuneCameraProtocol"],
            path: "Sources/DisplayTuneCameraChecks"
        )
    ],
    swiftLanguageModes: [.v5]
)
