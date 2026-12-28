import Gherkin
import SwiftEffectInference
import SwiftSyntax

/// What a scenario finds in the doc comments of its code.
extension EffectWorld {
    /// The doc comments of one function or variable.
    struct DocComment {
        let declaration: String
        /// `documentationLines(in:)` of its `documentationTrivia(for:)`.
        let lines: [String]
    }

    /// `When the doc comments are read`: those of each function and each `let` or `var` in the file, local ones
    /// included, in the order of the file.
    func readDocComments() throws {
        let finder = SyntaxFinder.Annotated(viewMode: .sourceAccurate)
        finder.walk(try requireFile())
        docComments = try finder.declarations.map { declaration in
            if let function = declaration.as(FunctionDeclSyntax.self) {
                let trivia = EffectAnnotationParser.documentationTrivia(for: function)
                return DocComment(
                    declaration: function.name.text, lines: EffectAnnotationParser.documentationLines(in: trivia)
                )
            }
            guard let variable = declaration.as(VariableDeclSyntax.self) else {
                throw StepFailure("A declaration is neither a function nor a variable: \(declaration)")
            }
            let trivia = EffectAnnotationParser.documentationTrivia(for: variable)
            return DocComment(
                declaration: try Self.name(of: variable), lines: EffectAnnotationParser.documentationLines(in: trivia)
            )
        }
    }

    func requireDocComments() throws -> [DocComment] {
        guard let docComments else {
            throw StepFailure("No doc comments were read yet: \"the doc comments are read\" comes first.")
        }
        return docComments
    }
}

/// The steps of `annotations/scanning.feature`.
extension EffectSteps {
    static func defineScanningSteps(in registry: inout StepRegistry<EffectWorld>) throws {
        try registry.define("the doc comments are read") { world, _ in
            try world.readDocComments()
        }
        try registry.define("the first word after {string} is:") { world, context in
            let marker = context.arguments[0].text
            let actual = try world.requireDocComments().map { comment in
                [comment.declaration, comment.lines.lazy.compactMap { word(after: marker, in: $0) }.first ?? ""]
            }
            let header = ["declaration", "word"]
            let expected = try rows(of: context.dataTable(), header: header)
            try expectEqual(rows: actual, expected, what: "The words after \(marker)", header: header)
        }
        try registry.define("the word after {string} in each line is:") { _, context in
            let marker = context.arguments[0].text
            let header = ["line", "word"]
            let expected = try rows(of: context.dataTable(), header: header)
            let actual = expected.map { [$0[0], word(after: marker, in: $0[0]) ?? ""] }
            try expect(actual.isEmpty == false, "The table has no lines.")
            try expectEqual(rows: actual, expected, what: "The words after \(marker)", header: header)
        }
        try registry.define("the doc comments have these lines:") { world, context in
            let actual = try world.requireDocComments().flatMap { comment in
                comment.lines.map { [comment.declaration, $0] }
            }
            let header = ["declaration", "line"]
            let expected = try rows(of: context.dataTable(), header: header)
            try expectEqual(rows: actual, expected, what: "The lines of the doc comments", header: header)
        }
    }

    private static func word(after marker: String, in line: String) -> String? {
        EffectAnnotationParser.token(after: marker, in: line)
    }

    /// The table's rows under its header, which must be `header`.
    private static func rows(of table: DataTable, header: [String]) throws -> [[String]] {
        try expect(
            table.header == header,
            "The table's columns are \"\(header.joined(separator: "\" and \""))\"."
        )
        return Array(table.rows.dropFirst())
    }
}
