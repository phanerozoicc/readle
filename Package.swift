// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "Readle",
    platforms: [.macOS(.v26)],
    products: [
        .executable(name: "Readle", targets: ["Readle"]),
        .library(name: "ReadleCore", targets: ["ReadleCore"]),
    ],
    dependencies: [
        .package(url: "https://github.com/groue/GRDB.swift.git", .upToNextMajor(from: "7.0.0")),
        .package(url: "https://github.com/nmdias/FeedKit.git", .upToNextMajor(from: "10.10.4")),
        .package(url: "https://github.com/scinfu/SwiftSoup.git", .upToNextMajor(from: "2.7.0")),
    ],
    targets: [
        .target(name: "ReadleScheduler"),
        .target(name: "ReadleDictionary"),
        .target(name: "ReadleLLM"),
        .target(name: "ReadleSpeech"),
        .target(name: "ReadleDesign"),
        .target(name: "ReadleSources", dependencies: [
            .product(name: "FeedKit", package: "FeedKit"),
            .product(name: "SwiftSoup", package: "SwiftSoup"),
        ]),
        .target(name: "ReadleCore", dependencies: [
            "ReadleScheduler",
            .product(name: "GRDB", package: "grdb.swift"),
        ]),
        .target(name: "ReadleModel", dependencies: [
            "ReadleCore", "ReadleDictionary", "ReadleLLM", "ReadleSources", "ReadleSpeech",
        ], exclude: ["CALLSHEET.md"]),
        .target(name: "ReadleReading", dependencies: ["ReadleModel", "ReadleDesign"]),
        .target(name: "ReadleReview", dependencies: ["ReadleModel", "ReadleDesign"]),
        .target(name: "ReadleGrammar", dependencies: ["ReadleModel", "ReadleDesign"]),
        .target(name: "ReadleSettings", dependencies: ["ReadleModel", "ReadleDesign"]),
        .executableTarget(name: "Readle", dependencies: [
            "ReadleModel", "ReadleDesign", "ReadleReading", "ReadleReview", "ReadleGrammar", "ReadleSettings",
        ]),
        .testTarget(name: "ReadleSchedulerTests", dependencies: ["ReadleScheduler"]),
        .testTarget(name: "ReadleDictionaryTests", dependencies: ["ReadleDictionary"]),
        .testTarget(name: "ReadleLLMTests", dependencies: ["ReadleLLM"]),
        .testTarget(name: "ReadleSourcesTests", dependencies: ["ReadleSources"]),
        .testTarget(name: "ReadleDesignTests", dependencies: ["ReadleDesign"]),
        .testTarget(name: "ReadleCoreTests", dependencies: ["ReadleCore"]),
        .testTarget(name: "ReadleReadingTests", dependencies: ["ReadleReading"]),
        .testTarget(name: "ReadleReviewTests", dependencies: ["ReadleReview"]),
        .testTarget(name: "ReadleSettingsTests", dependencies: ["ReadleSettings"]),
        .testTarget(name: "ReadleSpeechTests", dependencies: ["ReadleSpeech"]),
        .testTarget(name: "ReadleGrammarTests", dependencies: ["ReadleGrammar"]),
    ],
    swiftLanguageModes: [.v5]
)
