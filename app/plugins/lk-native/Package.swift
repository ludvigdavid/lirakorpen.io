// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "LkNative",
    platforms: [.iOS(.v16)],
    products: [
        .library(name: "LkNative", targets: ["LirakorpenPlugin"])
    ],
    dependencies: [
        // Seen from node_modules/lk-native, where npm copies this folder (install-links in .npmrc).
        .package(name: "capacitor-ios", path: "../../ios/App/CapApp-SPM/symlinks/capacitor-ios")
    ],
    targets: [
        .target(
            name: "LirakorpenPlugin",
            dependencies: [.product(name: "Capacitor", package: "capacitor-ios")],
            path: "ios/Sources/LirakorpenPlugin")
    ]
)
