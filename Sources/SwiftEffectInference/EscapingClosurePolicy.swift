import SwiftSyntax

/// Which closures run in a retry context of their own, so that what they do isn't
/// counted for the function around them.
///
/// These are the closures given to structured concurrency's task functions and to
/// SwiftUI's `.task { }`, which runs again when the view's identity changes.
/// Every other closure counts as part of the function, even one that runs later,
/// such as `DispatchQueue.async`'s.
///
/// Public because a consumer that goes through bodies itself has to stop where
/// `BodyEffectInferrer` does. SwiftProjectLint's idempotency rules do.
public enum EscapingClosurePolicy {

    /// Whether `closure` runs in a retry context of its own: whether the nearest
    /// call around it is a boundary.
    public static func isEscaping(_ closure: ClosureExprSyntax) -> Bool {
        var node = Syntax(closure).parent
        while let current = node {
            if let call = current.as(FunctionCallExprSyntax.self) {
                return isBoundary(call)
            }
            node = current.parent
        }
        return false
    }

    /// Whether `call` runs its closures in a retry context of their own: `Task { }`,
    /// or one of its other spellings, such as `Task.init { }` and
    /// `Task<Void, Never> { }`, a task group, or `.task { }`.
    public static func isBoundary(_ call: FunctionCallExprSyntax) -> Bool {
        let callee = withoutGenericArguments(call.calledExpression)
        guard let name = callee.referenceBaseName else { return false }
        if calleeNames.contains(name) { return true }
        guard taskMemberNames.contains(name),
              let base = callee.as(MemberAccessExprSyntax.self)?.base else { return false }
        return withoutGenericArguments(base).referenceBaseName == "Task"
    }

    private static func withoutGenericArguments(_ expression: ExprSyntax) -> ExprSyntax {
        expression.as(GenericSpecializationExprSyntax.self)?.expression ?? expression
    }

    private static let calleeNames: Set<String> = [
        "Task",
        "detached",
        "withTaskGroup",
        "withThrowingTaskGroup",
        "withDiscardingTaskGroup",
        "withThrowingDiscardingTaskGroup",
        "task",
    ]

    /// Members of `Task` that start one, with names that say little without it.
    private static let taskMemberNames: Set<String> = ["init", "immediate", "immediateDetached"]
}
