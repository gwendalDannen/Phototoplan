// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "Phototoplan",
    defaultLocalization: "fr",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .library(name: "HullGeometry", targets: ["HullGeometry"]),
        .library(name: "MeshKit", targets: ["MeshKit"]),
        .library(name: "Fairing", targets: ["Fairing"]),
        .library(name: "Capture", targets: ["Capture"]),
        .library(name: "Photogrammetry", targets: ["Photogrammetry"]),
        .library(name: "Micmac", targets: ["Micmac"]),
        .library(name: "Export", targets: ["Export"]),
        .executable(name: "Phototoplan", targets: ["PhototoplanApp"])
    ],
    targets: [
        .target(name: "HullGeometry"),
        .target(name: "MeshKit", dependencies: ["HullGeometry"]),
        .target(name: "Fairing", dependencies: ["HullGeometry"]),
        .target(name: "Capture"),
        .target(name: "Photogrammetry", dependencies: ["HullGeometry"]),
        .target(name: "Micmac", dependencies: ["Photogrammetry"]),
        .target(name: "Export", dependencies: ["HullGeometry", "Fairing"]),
        .executableTarget(
            name: "PhototoplanApp",
            dependencies: ["HullGeometry", "MeshKit", "Fairing", "Capture", "Photogrammetry", "Micmac", "Export"]
        ),
        .testTarget(name: "HullGeometryTests", dependencies: ["HullGeometry"]),
        .testTarget(name: "MeshKitTests", dependencies: ["MeshKit", "HullGeometry"]),
        .testTarget(name: "FairingTests", dependencies: ["Fairing", "HullGeometry"]),
        .testTarget(name: "MicmacTests", dependencies: ["Micmac", "HullGeometry"])
    ]
)
