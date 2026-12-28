import SwiftSyntax

/// The names a function's body declares, where each can be used, and which can be changed
/// without anything outside the function noticing.
///
/// Its parameters aren't among them, only those of the functions and closures inside it.
struct OwnVariables {
    private enum Kind {
        case variable
        /// `let`, which can be given its value later: `let sum: Int; sum = 1`.
        case constant
        /// A name for a value from somewhere else, as in `for note in notes` or `if let note`,
        /// and a parameter. What is written through it is an object, or `inout`.
        case other
    }

    private struct Binding {
        let kind: Kind
        /// The part of the source the name can be used in.
        let scope: Syntax
        /// Where the name starts to count, which is after its own first value.
        let start: AbsolutePosition

        func reaches(_ use: some SyntaxProtocol) -> Bool {
            start <= use.position && scope.position <= use.position && use.endPosition <= scope.endPosition
        }
    }

    private var bindings: [String: [Binding]] = [:]

    init(in body: some SyntaxProtocol) {
        let collector = Collector()
        collector.walk(body)
        bindings = collector.bindings
    }

    /// Whether `name` could be one of these where `use` is: it has been declared, in any scope.
    func mayContain(_ name: String, at use: some SyntaxProtocol) -> Bool {
        bindings[name, default: []].contains { $0.start <= use.position }
    }

    private func contains(_ name: String, at use: some SyntaxProtocol) -> Bool {
        bindings[name, default: []].contains { $0.reaches(use) }
    }

    /// Whether giving `name` a value where `use` is changes nothing outside.
    ///
    /// A name bound more than once has to be safe each time, so it doesn't matter which is meant.
    func canAssign(_ name: String, at use: some SyntaxProtocol) -> Bool {
        contains(name, at: use) && bindings[name, default: []].allSatisfy { $0.kind != .other }
    }

    /// The same for writing to a part of it, such as a property. Through a constant, only an object
    /// can be written to.
    func canWriteThrough(_ name: String, at use: some SyntaxProtocol) -> Bool {
        contains(name, at: use) && bindings[name, default: []].allSatisfy { $0.kind == .variable }
    }

    private final class Collector: SourceAccurateSyntaxVisitor {
        var bindings: [String: [Binding]] = [:]

        override func visit(_ node: IdentifierPatternSyntax) -> SyntaxVisitorContinueKind {
            let declaration = Self.declaration(of: node)
            add(node.identifier, declaration.kind, declaredBy: declaration.node)
            return .visitChildren
        }

        /// `{ [note = other] in … }`
        override func visit(_ node: ClosureCaptureSyntax) -> SyntaxVisitorContinueKind {
            add(node.name, .other, declaredBy: Syntax(node))
            return .visitChildren
        }

        override func visit(_ node: ClosureShorthandParameterSyntax) -> SyntaxVisitorContinueKind {
            add(node.name, .other, declaredBy: Syntax(node))
            return .visitChildren
        }

        override func visit(_ node: ClosureParameterSyntax) -> SyntaxVisitorContinueKind {
            add(node.secondName ?? node.firstName, .other, declaredBy: Syntax(node))
            return .visitChildren
        }

        override func visit(_ node: FunctionParameterSyntax) -> SyntaxVisitorContinueKind {
            add(node.secondName ?? node.firstName, .other, declaredBy: Syntax(node))
            return .visitChildren
        }

        private func add(_ name: TokenSyntax, _ kind: Kind, declaredBy node: Syntax) {
            let binding = Binding(kind: kind, scope: Self.scope(of: node), start: node.endPosition)
            bindings[name.unquotedName, default: []].append(binding)
        }

        /// What declares the name in `pattern`: the innermost `let` or `var` around it, if any.
        private static func declaration(of pattern: IdentifierPatternSyntax) -> (kind: Kind, node: Syntax) {
            var node = Syntax(pattern)
            while let parent = node.parent {
                if let declaration = parent.as(VariableDeclSyntax.self) {
                    let isVariable = declaration.bindingSpecifier.tokenKind == .keyword(.var)
                    return (isVariable ? .variable : .constant, parent)
                }
                if let condition = parent.as(OptionalBindingConditionSyntax.self) {
                    return (condition.bindingSpecifier.tokenKind == .keyword(.var) ? .variable : .other, parent)
                }
                if let value = parent.as(ValueBindingPatternSyntax.self) {
                    return (value.bindingSpecifier.tokenKind == .keyword(.var) ? .variable : .other, parent)
                }
                if parent.is(CodeBlockItemSyntax.self) || parent.is(ForStmtSyntax.self) { break }
                node = parent
            }
            return (.other, node)
        }

        /// The innermost block, branch, closure or function that `node` is declared for. A `guard`'s
        /// names are for the block it is in.
        private static func scope(of node: Syntax) -> Syntax {
            var node = node
            while let parent = node.parent {
                if let branch = parent.as(IfExprSyntax.self) { return Syntax(branch.body) }
                if let loop = parent.as(WhileStmtSyntax.self) { return Syntax(loop.body) }
                if let loop = parent.as(ForStmtSyntax.self) { return Syntax(loop.body) }
                if let clause = parent.as(CatchClauseSyntax.self) { return Syntax(clause.body) }
                if parent.is(CodeBlockItemListSyntax.self) || parent.is(SwitchCaseSyntax.self)
                    || parent.is(ClosureExprSyntax.self) || parent.is(FunctionDeclSyntax.self) {
                    return parent
                }
                node = parent
            }
            return node
        }
    }
}
