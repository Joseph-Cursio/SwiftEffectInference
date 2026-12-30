import Foundation
import Testing

/// Specs/OUTCOMES.md groups the features by what they let someone do, and each open scenario links to its issue. Both
/// go stale quietly, so these tests read the files.
struct OutcomesPageTests {
    private static let specs = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()

    private static func featureFiles() throws -> [String] {
        let files = try FileManager.default.subpathsOfDirectory(atPath: specs.path)
            .filter { $0.hasPrefix("Features/") && $0.hasSuffix(".feature") }
        try #require(!files.isEmpty, "No features found in \(specs.path)")
        return files
    }

    /// The page links to every feature file, and to none that isn't there.
    @Test
    func thePageListsEveryFeature() throws {
        let page = try String(contentsOf: Self.specs.appendingPathComponent("OUTCOMES.md"), encoding: .utf8)
        let targets = page.components(separatedBy: "](").dropFirst().map { target in
            String(target.prefix { !")#".contains($0) })
        }
        let links = Set(targets.filter { $0.hasPrefix("Features/") })
        let files = try Self.featureFiles()
        for file in files {
            #expect(links.contains(file), "Specs/OUTCOMES.md doesn't list \(file)")
        }
        for link in links {
            #expect(files.contains(link), "Specs/OUTCOMES.md links to \(link), which isn't there")
        }
    }

    /// Every `@wip` and `@undecided` scenario has a link to its issue in the comment above its tag.
    @Test
    func everyOpenScenarioLinksToItsIssue() throws {
        for file in try Self.featureFiles() {
            let text = try String(contentsOf: Self.specs.appendingPathComponent(file), encoding: .utf8)
            // The tags and comments since the last line that is neither.
            var above: [String] = []
            for (index, rawLine) in text.components(separatedBy: "\n").enumerated() {
                let line = rawLine.trimmingCharacters(in: .whitespaces)
                guard line.hasPrefix("#") || line.hasPrefix("@") else {
                    above = []
                    continue
                }
                above.append(line)
                let tags = line.hasPrefix("@") ? line.components(separatedBy: " ") : []
                guard tags.contains("@wip") || tags.contains("@undecided") else { continue }
                let hasLink = above.contains { $0.contains("/issues/") }
                #expect(hasLink, "\(file):\(index + 1) has no issue link above its tag")
            }
        }
    }
}
