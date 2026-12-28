import SwiftSyntax

// MARK: - Call parts

extension CallSiteEffectInferrer {

    /// What a call is made on, as far as its syntax says.
    ///
    /// `absent` and `unnamed` are kept apart because rules depend on the
    /// difference: `send(letter)` can be a closure's parameter, and
    /// `makeMailer().send(letter)` can't.
    enum Receiver: Equatable {
        /// Nothing is written in front of the callee: `foo()`, `.foo()`, or a
        /// constructor, `Foo()` or `Foo.init()`. Also a call that starts a
        /// postfix `#if`, whose receiver is written before the `#if` and isn't
        /// looked up.
        case absent
        /// A receiver with a name to go by: `x.foo()`, `a.x.foo()`, `x?.foo()`.
        case named(String)
        /// A receiver without a name of its own: `make().foo()`, `xs[0].foo()`.
        case unnamed

        /// The receiver's name, if it has one.
        var name: String? {
            if case .named(let name) = self { return name }
            return nil
        }
    }

    /// Extracts the callee's name and the receiver from a call's
    /// called-expression.
    ///
    /// - `foo()` → `("foo", .absent)`, and so does `.foo()`
    /// - `x.foo()` → `("foo", .named("x"))`
    /// - `x?.foo()`, `x!.foo()` → `("foo", .named("x"))`
    /// - `a.b.foo()` → `("foo", .named("b"))` — the *immediate-parent* segment of
    ///   a chained member access, matching the semantic "the thing that
    ///   exposes `.foo`." Enables the observational heuristic to match
    ///   `context.logger.info(...)` where `logger` is the logger-shaped
    ///   segment even though it isn't the outermost base.
    /// - `a.b.c.foo()` → `("foo", .named("c"))` — same rule extends to any depth.
    /// - `make().foo()`, `xs[0].foo()`, `(x as? X)?.foo()` → `("foo", .unnamed)`,
    ///   and so does any other receiver that is neither a name nor a member.
    /// - `Foo.init(...)` → `("Foo", .absent)` — normalised to the bare-identifier
    ///   form so the type-constructor whitelist fires on either spelling.
    ///   `A.B.init(...)` → `("B", .absent)` (immediate type name); `Foo<T>.init(...)`
    ///   → `("Foo", .absent)` (generic base peeled). `self.init(...)`
    ///   normalises to `("self", .absent)`, and `super.init(...)` stays
    ///   `("init", .unnamed)`. Neither name is on a whitelist.
    /// - A callee that is neither a name nor a member (`handlers[0]()`,
    ///   `make()()`, `foo?()`) → `nil`.
    static func callParts(of expr: ExprSyntax) -> (calleeName: String, receiver: Receiver)? {
        if let ref = expr.as(DeclReferenceExprSyntax.self) {
            return (ref.baseName.calleeName, .absent)
        }
        if let member = expr.as(MemberAccessExprSyntax.self) {
            let callee = member.declName.baseName.calleeName
            guard let base = member.base else {
                return (callee, .absent)
            }
            // `Type.init(...)` — treat the explicit-initializer form as
            // semantically identical to `Type(...)`. Without this normalisation
            // the type-constructor whitelist fires on `JSONDecoder()` but
            // misses `JSONDecoder.init()`, producing one stray diagnostic per
            // framework-response-builder call site that uses the explicit form.
            if callee == "init", let typeName = typeIdentifierName(of: base) {
                return (typeName, .absent)
            }
            return (callee, receiver(from: base))
        }
        return nil
    }

    /// The receiver that `base`, the expression in front of the callee's dot, is.
    /// Looks through `?` and `!`, which say how `x` is unwrapped and not what it is.
    private static func receiver(from base: ExprSyntax) -> Receiver {
        if let chained = base.as(OptionalChainingExprSyntax.self) {
            return receiver(from: chained.expression)
        }
        if let forced = base.as(ForceUnwrapExprSyntax.self) {
            return receiver(from: forced.expression)
        }
        return base.referenceBaseName.map(Receiver.named) ?? .unnamed
    }

    /// Extracts the leaf type identifier from an expression used as the
    /// base of a `.init(...)` call. Returns nil when the base is not a
    /// type reference the whitelist could match (closure calls, subscripts,
    /// tuple projections, etc.).
    ///
    /// - `Foo` → `"Foo"`
    /// - `A.B` → `"B"` (nested type; immediate leaf)
    /// - `Foo<T>` → `"Foo"` (generic-specialization base peeled)
    /// - `A.B<T>` → `"B"`
    static func typeIdentifierName(of expr: ExprSyntax) -> String? {
        // Peel a generic specialization (`Foo<T>` → `Foo`) then recurse; the
        // peeled expression is normally a plain reference / member access.
        if let spec = expr.as(GenericSpecializationExprSyntax.self) {
            return typeIdentifierName(of: spec.expression)
        }
        return expr.referenceBaseName
    }
}
