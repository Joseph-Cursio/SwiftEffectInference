// swift-tools-version: 6.1
import PackageDescription

let package = Package(
    name: "SwiftEffectInference",
    platforms: [
        .macOS(.v14),
        .iOS(.v17),
        .tvOS(.v17),
        .watchOS(.v10),
        .visionOS(.v1)
    ],
    products: [
        .library(
            name: "SwiftEffectInference",
            targets: ["SwiftEffectInference"]
        )
    ],
    dependencies: [
        // Per docs/SwiftEffectInference Design v0.2.md §8: swift-syntax is the
        // only required dep. No swift-testing in the library target (that's
        // the swift-property-based-via-Testing.framework trap that bit
        // SwiftInferProperties M1.1). No SPL- or SwiftInfer-specific types.
        // Pinned exact to match SwiftProjectLint (one of the two initial
        // consumers, on Swift 6.2). Bump alongside SPL's pin when SPL moves.
        // Canonical URL is swiftlang/swift-syntax (the repo's home since the
        // apple/ → swiftlang/ move); every consumer in the toolchain pins this
        // same spelling, because SwiftPM warns — and will eventually error —
        // when dependency chains reach one identity through different URLs.
        .package(url: "https://github.com/swiftlang/swift-syntax.git", exact: "603.0.2"),
        // Test-only: the Gherkin runner for the specs in Specs/. Only the EffectSpecs test target uses it, so a
        // package that depends on this one never fetches it.
        .package(url: "https://github.com/Joseph-Cursio/SwiftGherkin.git", from: "0.1.0")
    ],
    targets: [
        .target(
            name: "SwiftEffectInference",
            dependencies: [
                .product(name: "SwiftSyntax", package: "swift-syntax"),
                .product(name: "SwiftParser", package: "swift-syntax")
            ]
        ),
        // The living documentation: Specs/Features run as tests against the library. See Specs/README.md.
        .testTarget(
            name: "EffectSpecs",
            dependencies: [
                "SwiftEffectInference",
                .product(name: "SwiftSyntax", package: "swift-syntax"),
                .product(name: "SwiftParser", package: "swift-syntax"),
                .product(name: "Gherkin", package: "SwiftGherkin"),
                .product(name: "GherkinTesting", package: "SwiftGherkin")
            ],
            path: "Specs/EffectSpecs"
        ),
        .testTarget(
            name: "SwiftEffectInferenceTests",
            dependencies: [
                "SwiftEffectInference",
                .product(name: "SwiftSyntax", package: "swift-syntax"),
                .product(name: "SwiftParser", package: "swift-syntax")
            ]
        )
    ]
)
