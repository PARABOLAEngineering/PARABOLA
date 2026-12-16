// swift-tools-version: 6.0
import Foundation
import PackageDescription

// The Rust core as a dylib for the platform being built; scripts/build_visionos_sky.sh sets this.
let core = ProcessInfo.processInfo.environment["PARABOLA_CORE_DYLIB"] ?? "Frameworks/libparabola.dylib"

let package = Package(
    name: "ParabolaSky",
    defaultLocalization: "en",
    platforms: [.visionOS(.v2)],
    products: [.library(name: "ParabolaSky", targets: ["ParabolaSky"])],
    targets: [
        .target(name: "CParabola"),
        .target(
            name: "ParabolaSky",
            dependencies: ["CParabola"],
            resources: [.process("Resources")],
            swiftSettings: [.swiftLanguageMode(.v5)],
            linkerSettings: [.unsafeFlags(["-Xlinker", core])]
        ),
    ]
)
