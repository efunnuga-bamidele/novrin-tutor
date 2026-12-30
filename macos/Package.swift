// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "novrin-tutor",
    platforms: [.macOS(.v14)],
    dependencies: [.package(path: "../../novrin-kit")],
    targets: [
        .target(name: "TutorCore"),
        .executableTarget(name: "NovrinTutor", dependencies: [
            "TutorCore", .product(name: "NovrinKit", package: "novrin-kit"), .product(name: "NovrinUI", package: "novrin-kit"),
        ]),
        // Writes until a test kills it. Not part of the app
        .executableTarget(name: "TutorKill", dependencies: ["TutorCore"], path: "Tests/TutorKill"),
        .testTarget(name: "NovrinTutorTests", dependencies: ["NovrinTutor", "TutorCore"]),
        .testTarget(name: "TutorCoreTests", dependencies: ["TutorCore", "TutorKill"]),
    ],
    swiftLanguageModes: [.v6]
)
