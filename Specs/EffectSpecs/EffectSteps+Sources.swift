import Gherkin
import SwiftEffectInference

/// The steps about sources of nondeterminism, and about closures that run on their own.
extension EffectSteps {
    /// The columns `Then the sources are:` can have.
    enum SourceColumn: String, CaseIterable {
        case function
        case source
        case kind
        case line

        /// This part of `answer`. A function without a source has only its name.
        func value(in answer: EffectWorld.SourceAnswer) -> String {
            switch self {
            case .function: answer.name
            case .source: answer.source?.marker ?? ""
            case .kind: (answer.source?.kind).map(Self.words(for:)) ?? ""
            case .line: answer.line.map(String.init) ?? ""
            }
        }

        /// A kind as a feature writes it.
        private static func words(for kind: NondeterminismSource.Kind) -> String {
            switch kind {
            case .wallClockNow: "wall clock"
            case .wallClockOffset: "offset from now"
            case .monotonicClock: "monotonic clock"
            case .clockAcquisition: "clock"
            case .timedSuspension: "sleep"
            case .randomness: "random"
            case .identity: "identity"
            case .ambientEnvironment: "environment"
            }
        }
    }

    static func defineSourceSteps(in registry: inout StepRegistry<EffectWorld>) throws {
        try registry.define("sources of nondeterminism are looked for in every function") { world, _ in
            try world.findSources()
        }
        try registry.define("the sources are:") { world, context in
            let table = try context.dataTable()
            let columns: [SourceColumn] = try columns(of: table, first: .function)
            let actual = try world.requireSources().map { answer in columns.map { $0.value(in: answer) } }
            try expectEqual(
                rows: actual, Array(table.rows.dropFirst()), what: "The sources", header: table.header ?? []
            )
        }
        try registry.define("every closure is checked for running on its own") { world, _ in
            try world.checkClosures()
        }
        try registry.define("the closures that run on their own are:") { world, context in
            let table = try context.dataTable()
            let header = table.header ?? []
            try expect(header == ["closure", "on its own"], "The table's columns are \"closure\" and \"on its own\".")
            let actual = try world.requireOwnClosures().map { [$0.name, $0.isOnItsOwn ? "yes" : "no"] }
            try expectEqual(rows: actual, Array(table.rows.dropFirst()), what: "The closures", header: header)
        }
    }
}
