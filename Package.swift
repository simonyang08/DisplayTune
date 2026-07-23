// swift-tools-version: 6.0

import PackageDescription

let package = Package(
    name: "DisplayTune",
    platforms: [
        .macOS(.v13)
    ],
    products: [
        .library(name: "DisplayTuneCore", targets: ["DisplayTuneCore"]),
        .executable(name: "DisplayTune", targets: ["DisplayTune"]),
        .executable(name: "DisplayTuneCoreChecks", targets: ["DisplayTuneCoreChecks"]),
        .executable(name: "DisplayTuneICCChecks", targets: ["DisplayTuneICCChecks"])
    ],
    targets: [
        .target(
            name: "DisplayTuneCore",
            path: "Sources/DisplayTuneCore"
        ),
        .target(
            name: "DisplayTuneColorProfiles",
            path: "Sources/DisplayTuneColorProfiles"
        ),
        .executableTarget(
            name: "DisplayTune",
            dependencies: ["DisplayTuneCore", "DisplayTuneColorProfiles"],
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
        )
    ],
    swiftLanguageModes: [.v5]
)
