// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "TvGo",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .executable(name: "TvGo", targets: ["TvGo"])
    ],
    targets: [
        .executableTarget(
            name: "TvGo",
            path: "TvGo",
            resources: [
                .copy("Resources/channels.json")
            ]
        )
    ]
)
