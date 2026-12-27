import Gherkin
import SwiftEffectInference

/// The steps of `symbol-table.feature`.
extension EffectSteps {
    /// The columns `Then the symbol table has:` can have.
    enum SymbolColumn: String, CaseIterable {
        case signature
        case effect
        case source

        /// This part of `answer`.
        func value(in answer: EffectWorld.SymbolAnswer) -> String {
            switch self {
            case .signature: answer.signature
            case .effect: EffectSteps.name(of: answer.effect)
            case .source: Self.name(of: answer.provenance)
            }
        }

        private static func name(of provenance: EffectProvenance) -> String {
            switch provenance {
            case .declared: "declared"
            case let .bodyInferred(depth): "its body, depth \(depth)"
            case let .callSite(reason): "the call, \(reason)"
            }
        }
    }

    /// The columns `Then the calls find:` can have.
    enum LookupColumn: String, CaseIterable {
        case call
        case effect
        case declaration

        /// This part of `answer`. A call that finds nothing has `none` in both columns.
        func value(in answer: EffectWorld.LookupAnswer) -> String {
            switch self {
            case .call: answer.call
            case .effect: answer.effect.map(EffectSteps.name(of:)) ?? "none"
            case .declaration: answer.declaration?.description ?? "none"
            }
        }
    }

    static func defineSymbolTableSteps(in registry: inout StepRegistry<EffectWorld>) throws {
        try registry.define("the symbol table is built") { world, _ in
            try world.buildSymbolTable()
        }
        try registry.define("the symbol table has:") { world, context in
            let table = try context.dataTable()
            let columns: [SymbolColumn] = try columns(of: table, first: .signature)
            let actual = try world.symbols().map { answer in columns.map { $0.value(in: answer) } }
            try expectEqual(
                rows: actual, Array(table.rows.dropFirst()), what: "The signatures", header: table.header ?? []
            )
        }
        try registry.define("the calls find:") { world, context in
            let table = try context.dataTable()
            let columns: [LookupColumn] = try columns(of: table, first: .call)
            let actual = try world.lookups().map { answer in columns.map { $0.value(in: answer) } }
            try expectEqual(
                rows: actual, Array(table.rows.dropFirst()), what: "The calls", header: table.header ?? []
            )
        }
    }

    /// The columns in `table`'s header, of which `first` has to be the first.
    private static func columns<Column: RawRepresentable & CaseIterable & Equatable>(
        of table: DataTable, first: Column
    ) throws -> [Column] where Column.RawValue == String {
        let columns = try (table.header ?? []).map { name in
            guard let column = Column(rawValue: name) else {
                let known = Column.allCases.map(\.rawValue).joined(separator: ", ")
                throw StepFailure("The table has a column \"\(name)\". Its columns can be \(known).")
            }
            return column
        }
        try expect(columns.first == first, "The table's first column is \"\(first.rawValue)\".")
        return columns
    }
}
