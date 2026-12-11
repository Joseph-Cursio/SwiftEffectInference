import Foundation
import GherkinTesting

extension FeatureFiles {
    /// Every `.feature` file under Specs/Features, parsed and compiled once, for every test to read. The folder is
    /// found from this file's path, so it is the checkout's wherever the package is built.
    static let shared = Self(
        directory: URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("Features")
    )
}
