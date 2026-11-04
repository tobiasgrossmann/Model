// swift-tools-version:5.9
//
// Standalone test package for the FitCoachApp Swift sources.
//
// The app itself is built with Xcode (no .xcodeproj in this repo), so this
// package compiles the pure-Foundation parts of the app as a library target
// (`FitCoachCore`) and runs XCTest against them.
//
// Sources are pulled in via symlinks in Sources/FitCoachCore/ so the real
// files under App/FitCoachApp/ stay the single source of truth.
//
// Run with:
//   cd tests/swift && swift test
//
// Files intentionally EXCLUDED (they need iOS-only frameworks or llama.cpp):
//   - Services/LocalGGUFModelEngine.swift  (llama.cpp C symbols)
//   - ViewModels/ChatViewModel.swift       (references LocalGGUFModelEngine)
//   - Services/HealthDataService.swift     (HealthKit, iOS-only)
//   - Views/*                              (SwiftUI, not needed for unit tests)

import PackageDescription

let package = Package(
    name: "FitCoachCore",
    platforms: [
        .macOS(.v13)
    ],
    targets: [
        .target(
            name: "FitCoachCore",
            path: "Sources/FitCoachCore"
        ),
        .testTarget(
            name: "FitCoachTests",
            dependencies: ["FitCoachCore"],
            path: "Tests/FitCoachTests"
        ),
    ]
)
