// swift-tools-version:5.9
import PackageDescription

/// Only for `swift test` on a Mac: the parts of the engine that need neither UIKit nor Expo.
let package = Package(
  name: "RihaInkCore",
  platforms: [.macOS(.v13)],
  targets: [
    .target(name: "RihaInkCore", path: "Core"),
    .testTarget(name: "RihaInkCoreTests", dependencies: ["RihaInkCore"], path: "Tests"),
  ]
)
