import SwiftSyntax

/// Origin of an effect resolution, used by consumers (SPL for diagnostic
/// prose, SwiftInfer for explainability blocks) to distinguish declared
/// effects from inferred ones.
public enum EffectProvenance: Sendable, Equatable {
    case declared
    case bodyInferred(depth: Int)
    case callSite(reason: String)
}

// MARK: - Visitors (internal)

/// Collects every `FunctionDeclSyntax` in a source file. The shared core only
/// tracks effects; the execution-context axis (`@lint.context`) is a linting
/// concern and lives in its consumer.
///
/// Descent stops at closure expressions. A declaration written inside a closure
/// body cannot be called by name from outside it, so registering it would put a
/// signature in the table that no call site can legitimately resolve to — and,
/// worse, could collide with a real top-level declaration of the same shape.
/// `BodyEffectInferrer`'s collectors already stop at closures; these now agree.
final class FunctionDeclCollector: SourceAccurateSyntaxVisitor {

    var functions: [FunctionDeclSyntax] = []

    var types = TypeNames()

    override func visit(_ node: FunctionDeclSyntax) -> SyntaxVisitorContinueKind {
        functions.append(node)
        return .visitChildren
    }

    override func visit(_ node: TypeAliasDeclSyntax) -> SyntaxVisitorContinueKind {
        types.insert(alias: node.name.unquotedName, for: node.initializer.value)
        return .visitChildren
    }

    override func visit(_ node: GenericParameterSyntax) -> SyntaxVisitorContinueKind {
        types.insert(placeholder: node.name.unquotedName)
        return .visitChildren
    }

    override func visit(_ node: AssociatedTypeDeclSyntax) -> SyntaxVisitorContinueKind {
        types.insert(placeholder: node.name.unquotedName)
        return .visitChildren
    }

    override func visitPost(_ node: StructDeclSyntax) { types.insert(declared: node) }
    override func visitPost(_ node: ClassDeclSyntax) { types.insert(declared: node) }
    override func visitPost(_ node: EnumDeclSyntax) { types.insert(declared: node) }
    override func visitPost(_ node: ActorDeclSyntax) { types.insert(declared: node) }
    override func visitPost(_ node: ProtocolDeclSyntax) { types.insert(declared: node) }

    override func visit(_: ClosureExprSyntax) -> SyntaxVisitorContinueKind {
        .skipChildren
    }
}

/// Collects closure-typed property declarations that participate in the
/// pseudo-method registration path (`var search: @Sendable () -> Void`,
/// `let handler = { ... }`). Stops at closure expressions for the same reason
/// as `FunctionDeclCollector`.
final class ClosurePropertyDeclCollector: SourceAccurateSyntaxVisitor {

    var properties: [VariableDeclSyntax] = []

    override func visit(_ node: VariableDeclSyntax) -> SyntaxVisitorContinueKind {
        properties.append(node)
        return .visitChildren
    }

    override func visit(_: ClosureExprSyntax) -> SyntaxVisitorContinueKind {
        .skipChildren
    }
}

/// `true` if `decl` lives inside a function body, initializer, deinit, or
/// accessor. Function-local closure bindings can't be called by name from
/// outside their enclosing scope, so they don't participate in the
/// pseudo-method registration path.
///
/// Public because consumers building their own inference passes over the same
/// declarations need to apply the identical exclusion — `SwiftProjectLint`'s
/// upward inferrer being the motivating case.
public func isFunctionLocal(_ decl: VariableDeclSyntax) -> Bool {
    isInsideFunction(decl)
}

/// `isFunctionLocal(_:)` for any declaration.
func isInsideFunction(_ decl: some DeclSyntaxProtocol) -> Bool {
    var current: Syntax? = Syntax(decl).parent
    while let node = current {
        if node.is(FunctionDeclSyntax.self) ||
           node.is(InitializerDeclSyntax.self) ||
           node.is(DeinitializerDeclSyntax.self) ||
           node.is(AccessorDeclSyntax.self) {
            return true
        }
        current = node.parent
    }
    return false
}

/// Cross-file declared+inferred effect lookup. Keys entries on
/// `FunctionSignature` (the canonical bare-receiver form
/// `name(label1:label2:…)`), so two declarations collide only if they
/// would be indistinguishable at a call site without type info.
///
/// ## Collision policy
///
/// Unannotated declarations do **not** participate in collision detection.
/// The user's annotation expresses intent; an unannotated sibling is noise,
/// not ambiguity. That goes for one with the same signature. A function with
/// another signature that a call fits exactly is one Swift prefers to an annotated
/// one with a default value, so such a call has no declared effect. Types, access
/// and `async` aren't looked at, so this can take a function the call can't reach.
/// A trailing closure hides the signature; see `callees(of:)`. Body inference,
/// where a mistake is passed on to every caller, then takes an unannotated function
/// that the call could reach into account.
///
/// - Zero annotated declarations for a signature → no entry.
/// - Exactly one annotated declaration → entry stored.
/// - Multiple annotated declarations with matching effect → entry stored
///   (counts as one logical declaration).
/// - Multiple annotated declarations with conflicting effect → entry
///   withdrawn (`lookup` returns `nil`).
///
/// ## Lookup precedence
///
/// Consumers consult effects in this order:
/// ```
///   declared > collision-withdraw (silent) > upward-inferred > heuristic-downward > silent
/// ```
///
/// `EffectSymbolTable` covers the first three; the heuristic-downward
/// fallback is consumer-supplied (typically backed by
/// `CallSiteEffectInferrer`).
///
/// Origin: lifted from SwiftProjectLint's `EffectSymbolTable` during
/// migration step 3 of `docs/SwiftEffectInference Design v0.2.md` §10.
/// SPL's context-tracking (`@lint.context replayable` etc.) and once-reach
/// machinery stay in SPL — they're SPL-specific concerns and out of scope
/// for the shared core (design v0.2 §6).
public struct EffectSymbolTable: Sendable {

    public struct Entry: Sendable, Equatable {
        public let effect: Effect

        public init(effect: Effect) {
            self.effect = effect
        }
    }

    public private(set) var entriesBySignature: [FunctionSignature: Entry] = [:]

    /// Count of **annotated** definitions seen per signature. Unannotated
    /// declarations are not recorded here — only annotated ones participate
    /// in collision detection.
    private var annotatedCounts: [FunctionSignature: Int] = [:]

    /// Every function and closure property that `merge(source:parser:)` found, by bare name, with
    /// which of its parameters may be omitted at a call site.
    ///
    /// Needed because a declaration's label list names every parameter while a call
    /// site's names only the ones written: `createRequest(endpoint:method:body:queryItems:)`
    /// is called as `createRequest(endpoint:method:)` whenever the defaults suffice, and
    /// keying the lookup on equality alone silently misses it.
    private(set) var namesakes: [String: Namesakes] = [:]

    private(set) var typeNames = TypeNames()

    /// Effects inferred upward from un-annotated function bodies. Populated
    /// by `applyBodyInference(to:)` after declared effects are merged.
    /// Lookups go declared → collision → upward → silent, so these entries
    /// never override a declared one.
    var upwardInferredEffects: [FunctionSignature: BodyInference] = [:]

    public init() { /* spelled out only to make the no-argument initializer public */ }

    /// Builds a symbol table by walking every annotated function and
    /// closure-typed property in the source.
    public static func build(from source: SourceFileSyntax) -> Self {
        var table = Self()
        table.merge(source: source, parser: EffectAnnotationParser())
        return table
    }

    /// Adds every annotated declaration in `source` to this table, applying
    /// the collision policy, and notes the other functions and the names of types.
    /// Pass a configured `EffectAnnotationParser` to override the default attribute
    /// recognition.
    public mutating func merge(
        source: SourceFileSyntax,
        parser: EffectAnnotationParser = EffectAnnotationParser()
    ) {
        let funcCollector = FunctionDeclCollector()
        funcCollector.walk(source)
        typeNames.formUnion(funcCollector.types)
        for funcDecl in funcCollector.functions {
            let function = KnownFunction(funcDecl)
            if let effect = parser.parseEffect(declaration: funcDecl) {
                record(function, effect: effect)
            } else {
                namesakes[function.shape.name, default: Namesakes()].insert(function, effect: nil)
            }
        }

        // Closure-typed stored properties as pseudo-method declarations.
        // `@DependencyClient`-style macros expose
        // `var search: @Sendable (_ query: String) async throws -> T` as
        // callable `search(query:)`. Closure-literal bindings without a
        // type annotation also register when their explicit parameter
        // clause yields a derivable signature. Function-local bindings are
        // skipped — they can't be called by name from outside their scope.
        let propCollector = ClosurePropertyDeclCollector()
        propCollector.walk(source)
        for varDecl in propCollector.properties {
            guard let property = KnownFunction(varDecl) else { continue }
            if let effect = parser.parseEffect(declaration: varDecl) {
                record(property, effect: effect)
            } else {
                namesakes[property.shape.name, default: Namesakes()].insert(property, effect: nil)
            }
        }
    }

    /// Records one annotated occurrence of a function signature, with no parameter
    /// treated as omittable. Equivalent to a declaration whose parameters all lack
    /// defaults; prefer `record(shape:effect:)` when the declaration is to hand.
    public mutating func record(signature: FunctionSignature, effect: Effect) {
        record(
            shape: DeclarationShape(
                name: signature.name,
                parameters: signature.argumentLabels.map {
                    DeclarationShape.Parameter(label: $0, hasDefault: false)
                }
            ),
            effect: effect
        )
    }

    /// Records one annotated declaration, keeping both the exact-signature entry and
    /// the call-site shape that lets a caller omitting defaults still find it.
    /// Unannotated declarations are filtered out by `merge(source:parser:)` before
    /// reaching this method.
    public mutating func record(shape: DeclarationShape, effect: Effect) {
        record(KnownFunction(shape: shape), effect: effect)
    }

    private mutating func record(_ function: KnownFunction, effect: Effect) {
        let signature = function.shape.signature
        namesakes[signature.name, default: Namesakes()].insert(function, effect: effect)

        annotatedCounts[signature, default: 0] += 1
        let count = annotatedCounts[signature] ?? 0

        if count == 1 {
            entriesBySignature[signature] = Entry(effect: effect)
            return
        }

        if let existing = entriesBySignature[signature], existing.effect == effect {
            return
        }
        entriesBySignature.removeValue(forKey: signature)
    }

    /// Returns the declared effect for a **call-site** `signature`, or `nil` if no
    /// annotated declaration answers to it (zero declarations, or withdrawn by collision).
    ///
    /// An exact-signature entry wins, mirroring Swift's own preference for the overload
    /// that needs no defaults. If only an unannotated declaration has that signature, the
    /// answer is `nil`. Failing both, the annotated declarations sharing this bare
    /// name are asked whether they *could* have been called this way — which is how a call
    /// that omits a defaulted argument reaches its declaration at all. If several could,
    /// and they disagree about the effect, the lookup withdraws: guessing which overload
    /// the compiler picked would be worse than staying silent.
    public func effect(for signature: FunctionSignature) -> Effect? {
        effect(for: CallSiteShape(signature: signature))
    }

    /// Returns the declared effect for a call site, or `nil` if no annotated declaration
    /// answers to it (zero declarations, withdrawn by collision, or passed over for an
    /// unannotated one that fits exactly).
    ///
    /// Prefer this over the `FunctionSignature` overload wherever the call syntax is to hand.
    /// A call written with a trailing closure — `perform { }` against `func perform(action:)` —
    /// has no label for that argument at all, so it cannot be found by signature alone. Swift
    /// being made of trailing closures, looking up by bare signature is blind to a large share
    /// of real call sites.
    public func effect(for callSite: CallSiteShape) -> Effect? {
        let signature = callSite.signature

        // An exact signature wins, mirroring Swift's own preference for the overload that needs
        // no defaults. Only meaningful when nothing was sugared away.
        if callSite.trailingClosureCount == 0,
           let exact = entriesBySignature[signature]?.effect {
            return exact
        }
        // One withdrawn by collision stays withdrawn: its declarations are the ones that the
        // call reaches, and they disagree.
        return callees(of: callSite).declaredEffect
    }

    /// The one annotated declaration that `callSite` could have reached, or `nil` when none
    /// could, when several could and the choice is ambiguous, or when an unannotated function
    /// fits it exactly.
    ///
    /// As in `effect(for:)`, a declaration with the call's exact signature wins. Declarations
    /// with the same shape count as one, even if their effects differ, so there can be a
    /// declaration where `effect(for:)` is `nil`.
    ///
    /// Lets a consumer ask about the *declaration* behind a call — in particular, whether a
    /// parameter the call left out was one the declaration allowed it to leave out. That is the
    /// difference between "the caller omitted a required argument" (a compile error, not our
    /// problem) and "the caller took a default" (which, for an idempotency key, is a silent
    /// correctness hole).
    public func declaration(matching callSite: CallSiteShape) -> DeclarationShape? {
        let shapes = Set(callees(of: callSite).declared.map(\.function.shape))
        return shapes.count == 1 ? shapes.first : nil
    }

    /// `true` if two or more annotated declarations of `signature` were
    /// encountered, whether or not they agree on the effect.
    public func isCollision(signature: FunctionSignature) -> Bool {
        (annotatedCounts[signature] ?? 0) > 1
    }

    /// Returns the upward-inferred effect for `signature` if body analysis
    /// produced one, or `nil` otherwise.
    public func upwardInferredEffect(for signature: FunctionSignature) -> Effect? {
        upwardInferredEffects[signature]?.effect
    }

    /// Returns the upward-inferred effect *and depth* for `signature`. Use
    /// when callers need to surface hop depth in diagnostics.
    public func upwardInference(for signature: FunctionSignature) -> BodyInference? {
        upwardInferredEffects[signature]
    }

    /// Resolved-with-provenance lookup. Returns the most authoritative
    /// effect known for `signature` along with the path that produced it.
    /// Order: declared > upward-inferred > nil. Heuristic-downward is not
    /// consulted by the symbol table directly — call
    /// `CallSiteEffectInferrer.infer(call:imports:)` at the call site.
    public func lookupWithProvenance(
        for signature: FunctionSignature
    ) -> (Effect, EffectProvenance)? {
        if let declared = effect(for: signature) {
            return (declared, .declared)
        }
        if let upward = upwardInference(for: signature) {
            return (upward.effect, .bodyInferred(depth: upward.depth))
        }
        return nil
    }
}
