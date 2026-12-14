// swift-tools-version:5.10
import PackageDescription

let testingFrameworks = "/Library/Developer/CommandLineTools/Library/Developer/Frameworks"
let testingLibs = "/Library/Developer/CommandLineTools/Library/Developer/usr/lib"

let package = Package(
    name: "Quadra",
    platforms: [.macOS(.v14)],
    products: [
        .library(name: "CalcEngine", targets: ["CalcEngine"]),
        .executable(name: "Quadra", targets: ["Quadra"]),
    ],
    targets: [
        .target(name: "CalcEngine"),
        .executableTarget(name: "Quadra", dependencies: ["CalcEngine"]),
        .testTarget(
            name: "CalcEngineTests",
            dependencies: ["CalcEngine"],
            // With only the Command Line Tools installed (no Xcode), swift-testing lives here.
            swiftSettings: [.unsafeFlags(["-F", testingFrameworks])],
            linkerSettings: [.unsafeFlags(["-F", testingFrameworks, "-Xlinker", "-rpath", "-Xlinker", testingFrameworks, "-Xlinker", "-rpath", "-Xlinker", testingLibs])]
        ),
    ]
)
