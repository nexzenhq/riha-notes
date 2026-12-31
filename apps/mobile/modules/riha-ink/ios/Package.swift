// swift-tools-version:5.9
import PackageDescription

/// Only for `swift test` on a Mac: the parts of the engine that need neither UIKit nor Expo.
let package = Package(
  name: "RihaInkCore",
  platforms: [.macOS(.v13)],
  // The app gets the same version through RihaInk.podspec.
  dependencies: [.package(url: "https://github.com/weichsel/ZIPFoundation.git", .upToNextMinor(from: "0.9.21"))],
  targets: [
    .target(name: "RihaInkCore", dependencies: ["ZIPFoundation"], path: "Core"),
    .testTarget(name: "RihaInkCoreTests", dependencies: ["RihaInkCore", "ZIPFoundation"], path: "Tests"),
  ]
)
