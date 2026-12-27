import Gherkin
import SwiftEffectInference

/// The steps of `lattice.feature`. They need no Swift file: the effects are written in the feature.
extension EffectSteps {
    /// Every effect, the safest to run again first. One that `Effect` gains has to be added here: `name(of:)` won't
    /// compile until it has a name.
    private static let effects: [Effect] = [
        .pure, .observational, .idempotent, .externallyIdempotent(keyParameter: nil), .nonIdempotent
    ]

    static func defineLatticeSteps(in registry: inout StepRegistry<EffectWorld>) throws {
        try registry.define("the effects, the safest first, are:") { _, context in
            let table = try context.dataTable()
            let header = table.header ?? []
            try expect(header == ["effect", "rank"], "The table's columns are \"effect\" and \"rank\".")
            let actual = effects.sorted { $0.rank < $1.rank }.map { [name(of: $0), String($0.rank)] }
            try expectEqual(rows: actual, Array(table.rows.dropFirst()), what: "The effects", header: header)
        }
        try registry.define("combining two effects gives:") { _, context in
            let table = try context.dataTable()
            let header = ["combined with"] + effects.map(name(of:))
            try expect(table.header == header, "The table's columns are \(header.joined(separator: ", ")).")
            let actual = effects.map { first in [name(of: first)] + effects.map { name(of: first.lub($0)) } }
            try expectEqual(rows: actual, Array(table.rows.dropFirst()), what: "The combined effects", header: header)
        }
        try registry.define("combining lists of effects gives:") { _, context in
            let table = try context.dataTable()
            let header = table.header ?? []
            try expect(header == ["effects", "combined"], "The table's columns are \"effects\" and \"combined\".")
            let expected = Array(table.rows.dropFirst())
            try expect(!expected.isEmpty, "The table has no lists to combine.")
            let actual = try expected.map { row in
                [row[0], Effect.lub(of: try effects(in: row[0])).map(name(of:)) ?? "none"]
            }
            try expectEqual(rows: actual, expected, what: "The combined effects", header: header)
        }
    }

    /// An effect as a feature writes it: the name of its case, with the key's parameter if it has one.
    private static func name(of effect: Effect) -> String {
        switch effect {
        case .pure: "pure"
        case .observational: "observational"
        case .idempotent: "idempotent"
        case .externallyIdempotent(keyParameter: nil): "externallyIdempotent"
        case .externallyIdempotent(keyParameter: let key?): "externallyIdempotent(by: \(key))"
        case .nonIdempotent: "nonIdempotent"
        }
    }

    /// The effects in a table's cell, with commas between them. An empty cell has none.
    private static func effects(in cell: String) throws -> [Effect] {
        guard !cell.isEmpty else { return [] }
        return try cell.split(separator: ",", omittingEmptySubsequences: false).map { part in
            let text = part.drop { $0 == " " }
            if let effect = effects.first(where: { name(of: $0) == text }) { return effect }
            let opening = "externallyIdempotent(by: "
            if text.hasPrefix(opening), text.hasSuffix(")"), text.count > opening.count + 1 {
                return .externallyIdempotent(keyParameter: String(text.dropFirst(opening.count).dropLast()))
            }
            throw StepFailure("\"\(text)\" isn't an effect.")
        }
    }
}
