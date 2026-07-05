// swift-tools-version: 5.5

import PackageDescription

let package = Package(
    name: "TCMSMacClient",
    platforms: [
        .macOS(.v12)
    ],
    products: [
        .executable(name: "TCMSMacClient", targets: ["TCMSMacClient"])
    ],
    targets: [
        .executableTarget(
            name: "TCMSMacClient",
            path: "Sources/TCMSMacClient"
        )
    ]
)
