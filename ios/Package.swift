// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "DeepLinkRouter",
    platforms: [.iOS(.v15), .macOS(.v13)],
    products: [
        .library(name: "DeepLinkRouter", targets: ["DeepLinkRouter"]),
    ],
    targets: [
        .target(name: "DeepLinkRouter"),
        .target(name: "DemoAuth"),
        .testTarget(
            name: "DeepLinkRouterTests",
            dependencies: ["DeepLinkRouter", "DemoAuth"]
        ),
    
    ]
)
