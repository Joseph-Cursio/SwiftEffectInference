import SwiftEffectInference
import SwiftSyntax

/// The visitors that find what a scenario asks about, each in the order of the file.
enum SyntaxFinder {
    /// Collects every function declaration, wherever it is.
    final class Functions: SyntaxVisitor {
        private(set) var functions: [FunctionDeclSyntax] = []

        override func visit(_ node: FunctionDeclSyntax) -> SyntaxVisitorContinueKind {
            functions.append(node)
            return .visitChildren
        }
    }

    /// Collects every closure, wherever it is, nested ones included.
    final class Closures: SyntaxVisitor {
        private(set) var closures: [ClosureExprSyntax] = []

        override func visit(_ node: ClosureExprSyntax) -> SyntaxVisitorContinueKind {
            closures.append(node)
            return .visitChildren
        }
    }

    /// Collects every accessor block, wherever it is: that of each computed or observed property and each subscript.
    final class Accessors: SyntaxVisitor {
        private(set) var accessors: [AccessorBlockSyntax] = []

        override func visit(_ node: AccessorBlockSyntax) -> SyntaxVisitorContinueKind {
            accessors.append(node)
            return .visitChildren
        }
    }

    /// Collects every declaration `EffectAnnotationParser` can be asked about, wherever it is: each function, and each
    /// `let` or `var`.
    final class Annotated: SyntaxVisitor {
        private(set) var declarations: [DeclSyntax] = []

        override func visit(_ node: FunctionDeclSyntax) -> SyntaxVisitorContinueKind {
            declarations.append(DeclSyntax(node))
            return .visitChildren
        }

        override func visit(_ node: VariableDeclSyntax) -> SyntaxVisitorContinueKind {
            declarations.append(DeclSyntax(node))
            return .visitChildren
        }
    }

    /// Finds the first source of nondeterminism: a call, or a member that isn't called, such as `Date.now`.
    final class Sources: SyntaxVisitor {
        private(set) var first: NondeterminismSource?

        override func visit(_ node: FunctionCallExprSyntax) -> SyntaxVisitorContinueKind {
            first = first ?? NondeterminismSources.source(of: node)
            return first == nil ? .visitChildren : .skipChildren
        }

        override func visit(_ node: MemberAccessExprSyntax) -> SyntaxVisitorContinueKind {
            first = first ?? NondeterminismSources.source(of: node)
            return first == nil ? .visitChildren : .skipChildren
        }
    }

    /// Collects every call, wherever it is. In a chain, the last call comes first: `a().b()`, then `a()`.
    final class Calls: SyntaxVisitor {
        private(set) var calls: [FunctionCallExprSyntax] = []

        override func visit(_ node: FunctionCallExprSyntax) -> SyntaxVisitorContinueKind {
            calls.append(node)
            return .visitChildren
        }
    }
}
