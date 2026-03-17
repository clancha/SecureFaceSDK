// swift-tools-version: 5.9

import PackageDescription

let package = Package(
    name: "SecureFaceSDK",
    platforms: [
        .iOS(.v15),
    ],
    products: [
        .library(
            name: "SecureFaceSDK",
            targets: ["SecureFaceSDK"]
        ),
    ],
    targets: [
        .target(
            name: "SecureFaceSDK",
            resources: [
                .process("Resources/Models")
            ]
        ),
        .testTarget(
            name: "SecureFaceSDKTests",
            dependencies: ["SecureFaceSDK"]
        ),
    ]
)
