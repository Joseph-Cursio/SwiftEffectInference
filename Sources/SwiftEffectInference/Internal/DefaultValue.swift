import SwiftSyntax

/// What a call runs if it leaves out a parameter.
enum DefaultValue: Int, Sendable, Hashable {
    /// Nothing: made of literals, implicit members such as `.standard` and closures without statements.
    /// Also stands for no default value.
    case harmless
    /// The name of something, which is run only if it is a function: `then: () -> Void = notify`.
    case name
    /// Something, now or when the function calls it: `key: Key = makeKey()` or `then: () -> Void = { notify() }`.
    case code

    init(_ parameter: FunctionParameterSyntax) {
        guard let value = parameter.defaultValue?.value else {
            self = .harmless
            return
        }
        let finder = Finder()
        finder.walk(value)
        self = finder.found
    }

    private final class Finder: SourceAccurateSyntaxVisitor {
        private(set) var found = DefaultValue.harmless
        /// How many collections, tuples and operators the node is in, where a name can be a function though the
        /// parameter's own type isn't one, or can be run by the operator.
        private var depth = 0

        private static let sourceMacros: Set<String> = [
            "column", "dsohandle", "file", "fileID", "filePath", "function", "isolation", "line",
        ]

        private func note(_ value: DefaultValue) {
            let atLeast = value == .name && depth > 0 ? .code : value
            if atLeast.rawValue > found.rawValue { found = atLeast }
        }

        override func visit(_: FunctionCallExprSyntax) -> SyntaxVisitorContinueKind {
            note(.code)
            return .skipChildren
        }

        override func visit(_: SubscriptCallExprSyntax) -> SyntaxVisitorContinueKind {
            note(.code)
            return .skipChildren
        }

        override func visit(_ node: MacroExpansionExprSyntax) -> SyntaxVisitorContinueKind {
            if !Self.sourceMacros.contains(node.macroName.text) { note(.code) }
            return .skipChildren
        }

        override func visit(_ node: ClosureExprSyntax) -> SyntaxVisitorContinueKind {
            if !node.statements.isEmpty { note(.code) }
            return .skipChildren
        }

        override func visit(_: DeclReferenceExprSyntax) -> SyntaxVisitorContinueKind {
            note(.name)
            return .skipChildren
        }

        override func visit(_ node: MemberAccessExprSyntax) -> SyntaxVisitorContinueKind {
            // An implicit member, or a type: `.standard`, `Card.self`.
            let isType = node.declName.baseName.tokenKind == .keyword(.self)
            guard let base = node.base, !isType else { return .skipChildren }
            walk(base)
            return .skipChildren
        }

        override func visit(_: KeyPathExprSyntax) -> SyntaxVisitorContinueKind {
            .skipChildren
        }

        override func visit(_: ArrayExprSyntax) -> SyntaxVisitorContinueKind {
            depth += 1
            return .visitChildren
        }

        override func visitPost(_: ArrayExprSyntax) { depth -= 1 }

        override func visit(_: DictionaryExprSyntax) -> SyntaxVisitorContinueKind {
            depth += 1
            return .visitChildren
        }

        override func visitPost(_: DictionaryExprSyntax) { depth -= 1 }

        override func visit(_ node: TupleExprSyntax) -> SyntaxVisitorContinueKind {
            if node.elements.count > 1 { depth += 1 }
            return .visitChildren
        }

        override func visitPost(_ node: TupleExprSyntax) {
            if node.elements.count > 1 { depth -= 1 }
        }

        override func visit(_: PrefixOperatorExprSyntax) -> SyntaxVisitorContinueKind {
            depth += 1
            return .visitChildren
        }

        override func visitPost(_: PrefixOperatorExprSyntax) { depth -= 1 }

        override func visit(_: PostfixOperatorExprSyntax) -> SyntaxVisitorContinueKind {
            depth += 1
            return .visitChildren
        }

        override func visitPost(_: PostfixOperatorExprSyntax) { depth -= 1 }
    }
}
