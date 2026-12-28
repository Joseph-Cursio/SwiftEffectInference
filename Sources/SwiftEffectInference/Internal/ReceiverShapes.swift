import SwiftSyntax

/// The resolved type of a method-call receiver, expressed as a type-name
/// classification rather than a full Swift type. This is **syntactic**
/// inference — it reads what the source literally says (parameter
/// annotations, pattern-binding annotations, literal shapes) and does not
/// perform semantic resolution. Cases the resolver cannot classify
/// lexically return `.unresolved`.
public enum ResolvedReceiverType: Equatable, Sendable {
    /// A well-known stdlib collection or wrapper type. The `String` payload
    /// is the bare type name (`"Array"`, `"Set"`, `"Dictionary"`, `"String"`,
    /// `"Optional"`). Used by `StdlibIdempotentMutations` to suppress bare-name
    /// inference matches on stdlib operations.
    case stdlibCollection(String)

    /// A user-defined or non-excluded type, identified by name only.
    case named(String)

    /// The receiver's type cannot be determined from syntax alone.
    /// Typical causes: the result of a function, a type declared in another
    /// file, a closure's parameter without a type.
    case unresolved
}

/// Phase-2 second-slice receiver-type resolver.
///
/// Given a method call `receiver.method(...)`, attempts to identify the
/// `receiver`'s type name using **source-local evidence only**:
///
/// - **The value itself**: a literal, or a constructor call such as `Queue()`,
///   `[Int]()` or `Set<String>.init()`.
/// - **A name**: the nearest parameter, local variable or property of an enclosing
///   type that declares it, by its type annotation or else its first value. That
///   value is looked at the same way, so a copy has the type of what it copies.
/// - **A part of another value**: a dictionary's or array's element, a property of
///   a type in the same file, or what an optional wraps.
/// - **The value that `reduce(into:)` fills**, by the call's first argument.
/// - **Anything else** → `.unresolved`.
///
/// The resolver never guesses: when the file doesn't say what the type is, or its
/// declarations of that name disagree, the result is `.unresolved` and the
/// bare-name heuristic proceeds unchanged.
///
/// ## What others see
///
/// A value that others see a change to is `.unresolved` too, whatever its type:
/// what is done to it outlives the call, so the name still counts. That is
///
/// - an `inout` parameter, and a closure's parameter without a type, which can be one,
/// - a file's own variable,
/// - a property of a class, actor or protocol type, unless the function has made
///   the object itself, as in `let report = Report()`,
/// - a struct's property that is stored elsewhere, by a wrapper such as `@Binding`
///   or a `nonmutating set`,
/// - a part of any of these, or of something that the file doesn't say enough about.
///
/// A copy is the function's own. So are the properties of the type that the
/// function is in, even if that is a class, and what a function around it declares.
///
/// ## Shadowing
///
/// The optional `localTypes` parameter protects against a project redefining
/// a stdlib name (e.g. declaring its own `Array` type). If the type name
/// resolves to one of the stdlib names *and* `localTypes` contains that
/// name, the result is downgraded to `.named` — the stdlib exclusion table
/// won't fire on a user-defined shadow.
public enum ReceiverShapes {

    /// Convenience wrapper that extracts the receiver expression from a
    /// method call. For `x.foo(y)` returns the resolution of `x`. For
    /// `foo(y)` (no receiver) returns `.unresolved`.
    public static func resolve(
        receiverOf call: FunctionCallExprSyntax,
        localTypes: Set<String> = []
    ) -> ResolvedReceiverType {
        guard let member = call.calledExpression.as(MemberAccessExprSyntax.self),
              let base = member.base else {
            return .unresolved
        }
        return resolve(base, localTypes: localTypes)
    }

    /// Resolves a single receiver expression. Public so that the inferrer
    /// (and future callers) can operate on arbitrary expressions without
    /// routing through a `FunctionCallExprSyntax`.
    public static func resolve(
        _ expr: ExprSyntax,
        localTypes: Set<String> = []
    ) -> ResolvedReceiverType {
        switch ReceiverTypeFinder().receiverType(of: expr) {
        case .collection(let name, _):
            // The caller may have recorded the type as it was declared, backticks and all.
            let isShadowed = localTypes.contains(name) || localTypes.contains("`\(name)`")
            return isShadowed ? .named(name) : .stdlibCollection(name)

        case .named(let name):
            return .named(name)

        case .unknown:
            return .unresolved
        }
    }
}
