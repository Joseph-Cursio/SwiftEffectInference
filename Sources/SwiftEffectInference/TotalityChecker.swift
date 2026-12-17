import SwiftSyntax

/// Walks a function body looking for a trap it was told about: `x!`, `try!`, `as!`, or a call to one
/// of `trapFunctions`, bare or written `Swift.fatalError(…)`.
///
/// **Not a proof that nothing traps.** These stay unseen, each for a reason (#47):
///
/// - **Division, subscripts and overflow.** Syntax alone can't tell a trapping `/` from a
///   floating-point one, or an array's subscript from a dictionary's, so refuting on them would refute
///   a large part of all pure code.
/// - **`exit`, `_exit`, `abort` and `dispatchPrecondition`.** `exit` and `abort` are names a project
///   may well give a function of its own, and a bare call doesn't say whose it is.
final class TotalityChecker: SourceAccurateSyntaxVisitor {

    /// The first trap seen, or `nil` when there is none of them. Which trap it is, not
    /// merely that there is one: `x!` and `fatalError("unreachable")` call for
    /// different advice, and the second names its own callee.
    private(set) var trap: PurityRefutation.Partiality?

    /// Standard-library trap functions: reaching them means the function has no
    /// return value for some inputs.
    private static let trapFunctions: Set<String> = [
        "fatalError", "preconditionFailure", "precondition",
        "assert", "assertionFailure",
    ]

    private func record(_ partiality: PurityRefutation.Partiality) {
        if trap == nil { trap = partiality }
    }

    override func visit(_ node: ForceUnwrapExprSyntax) -> SyntaxVisitorContinueKind {
        _ = node
        record(.forceUnwrap)
        return .skipChildren
    }

    override func visit(_ node: TryExprSyntax) -> SyntaxVisitorContinueKind {
        if node.questionOrExclamationMark?.text == "!" { record(.forcedTry) }
        return .visitChildren
    }

    override func visit(_ node: AsExprSyntax) -> SyntaxVisitorContinueKind {
        if node.questionOrExclamationMark?.text == "!" { record(.forcedCast) }
        return .visitChildren
    }

    // Raw (unfolded) parse trees represent `x as! T` as an `UnresolvedAsExprSyntax`
    // inside a `SequenceExprSyntax`; the folded `AsExprSyntax` form only appears
    // after operator-precedence folding, which the linter doesn't run.
    override func visit(_ node: UnresolvedAsExprSyntax) -> SyntaxVisitorContinueKind {
        if node.questionOrExclamationMark?.text == "!" { record(.forcedCast) }
        return .visitChildren
    }

    override func visit(_ node: FunctionCallExprSyntax) -> SyntaxVisitorContinueKind {
        if let callee = Self.freeFunctionName(node.calledExpression), Self.trapFunctions.contains(callee) {
            record(.trap(callee))
        }
        return .visitChildren
    }

    /// The name of the function called, when it is written bare or as a member of the `Swift` module.
    /// Any other base makes it a method that only shares the name: `log.precondition(…)`.
    private static func freeFunctionName(_ callee: ExprSyntax) -> String? {
        if let reference = callee.as(DeclReferenceExprSyntax.self) { return reference.baseName.unquotedName }
        guard let member = callee.as(MemberAccessExprSyntax.self),
              member.base?.as(DeclReferenceExprSyntax.self)?.baseName.unquotedName == "Swift"
        else { return nil }
        return member.declName.baseName.unquotedName
    }
}
