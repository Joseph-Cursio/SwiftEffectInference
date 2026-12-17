import SwiftSyntax

/// Finds the `async` or `throws` Swift infers for a closure that writes neither.
///
/// A named function has to declare its effects, so its signature can be believed. A closure
/// doesn't, and hardly ever does: `{ try parse($0) }` is `throws` because of its body.
///
/// The rule is Swift's own, which is syntactic: an `await`, an `async let` or a `for await` makes the
/// closure `async`, and a `try` or a `throw` that nothing in the closure handles makes it throw.
/// `try?` and a `do` whose `catch` takes every error handle it, but only for errors: an `await`
/// inside them still suspends. What a nested closure or declaration does is its own effect, except
/// in a closure's capture list, which the enclosing one evaluates.
///
/// Walk the closure's **statements**: its own capture list runs where the closure is written.
final class InferredClosureEffectChecker: SourceAccurateSyntaxVisitor {

    /// Whether the closure suspends.
    private var suspends = false

    /// The first error nothing in the closure handles.
    private var unhandledError: PurityRefutation?

    /// How many `try?`s and caught `do`s enclose the node being visited.
    private var handlerDepth = 0

    /// Suspending comes first, as a written `async` comes before a written `throws`.
    var refutation: PurityRefutation? {
        suspends ? .inferredAsync : unhandledError
    }

    private func recordError(_ refutation: PurityRefutation) {
        if handlerDepth == 0, unhandledError == nil { unhandledError = refutation }
    }

    // MARK: - Suspending

    override func visit(_: AwaitExprSyntax) -> SyntaxVisitorContinueKind {
        suspends = true
        return .visitChildren
    }

    override func visit(_ node: ForStmtSyntax) -> SyntaxVisitorContinueKind {
        if node.awaitKeyword != nil { suspends = true }
        return .visitChildren
    }

    override func visit(_ node: VariableDeclSyntax) -> SyntaxVisitorContinueKind {
        if node.modifiers.contains(where: { $0.name.tokenKind == .keyword(.async) }) { suspends = true }
        return .visitChildren
    }

    // MARK: - Throwing

    override func visit(_: ThrowStmtSyntax) -> SyntaxVisitorContinueKind {
        recordError(.uncaughtThrow)
        return .visitChildren
    }

    override func visit(_ node: TryExprSyntax) -> SyntaxVisitorContinueKind {
        if node.questionOrExclamationMark == nil {
            recordError(.propagatedTry)
        } else {
            handlerDepth += 1
        }
        return .visitChildren
    }

    override func visitPost(_ node: TryExprSyntax) {
        if node.questionOrExclamationMark != nil { handlerDepth -= 1 }
    }

    override func visit(_ node: CodeBlockSyntax) -> SyntaxVisitorContinueKind {
        if Self.isCaughtBody(node) { handlerDepth += 1 }
        return .visitChildren
    }

    override func visitPost(_ node: CodeBlockSyntax) {
        if Self.isCaughtBody(node) { handlerDepth -= 1 }
    }

    /// Whether `block` is the body of a `do` with a `catch` that takes every error. The `catch`
    /// bodies are not: an error thrown in one leaves the closure.
    private static func isCaughtBody(_ block: CodeBlockSyntax) -> Bool {
        guard let statement = block.parent?.as(DoStmtSyntax.self), statement.body.id == block.id else { return false }
        return statement.catchClauses.contains { clause in
            clause.catchItems.isEmpty || clause.catchItems.contains(where: takesEveryError)
        }
    }

    /// `catch let error` and `catch _`. Swift takes `catch is Error` and a parenthesised name to be
    /// exhaustive too; those are rare enough to over-refute.
    private static func takesEveryError(_ item: CatchItemSyntax) -> Bool {
        guard item.whereClause == nil, let pattern = item.pattern else { return false }
        if let binding = pattern.as(ValueBindingPatternSyntax.self) {
            return binding.pattern.is(IdentifierPatternSyntax.self) || isWildcard(binding.pattern)
        }
        return isWildcard(pattern)
    }

    /// `_`, which parses as an expression where a pattern may be one.
    private static func isWildcard(_ pattern: PatternSyntax) -> Bool {
        pattern.is(WildcardPatternSyntax.self)
            || pattern.as(ExpressionPatternSyntax.self)?.expression.is(DiscardAssignmentExprSyntax.self) == true
    }

    // MARK: - Effects that belong to something else

    override func visit(_ node: ClosureExprSyntax) -> SyntaxVisitorContinueKind {
        if let captures = node.signature?.capture { walk(captures) }
        return .skipChildren
    }

    override func visit(_: FunctionDeclSyntax) -> SyntaxVisitorContinueKind { .skipChildren }
    override func visit(_: AccessorBlockSyntax) -> SyntaxVisitorContinueKind { .skipChildren }
    override func visit(_: StructDeclSyntax) -> SyntaxVisitorContinueKind { .skipChildren }
    override func visit(_: ClassDeclSyntax) -> SyntaxVisitorContinueKind { .skipChildren }
    override func visit(_: EnumDeclSyntax) -> SyntaxVisitorContinueKind { .skipChildren }
    override func visit(_: ActorDeclSyntax) -> SyntaxVisitorContinueKind { .skipChildren }
}
