import SwiftSyntax

// MARK: - Which functions a call could reach

/// The functions with one name in an `EffectSymbolTable`, in the order they were found.
struct Namesakes: Sendable {
    private(set) var declared: [(function: KnownFunction, effect: Effect)] = []
    /// Different functions that declare no effect.
    private(set) var undeclared: [KnownFunction] = []
    private var seen: Set<KnownFunction> = []
    /// The signatures of those in `undeclared` that Swift can prefer to another.
    private(set) var preferableSignatures: Set<FunctionSignature> = []

    mutating func insert(_ function: KnownFunction, effect: Effect?) {
        if let effect {
            declared.append((function, effect))
        } else if seen.insert(function).inserted {
            undeclared.append(function)
            if function.reach == .anywhere { preferableSignatures.insert(function.shape.signature) }
        }
    }
}

extension EffectSymbolTable {

    /// The functions that a call could reach, as far as syntax tells.
    struct Callees {
        /// Those that declare an effect.
        var declared: [Callee] = []
        /// Those that don't, apart from any with the signature of one that does: next to it, they are noise.
        var undeclared: [Callee] = []

        /// Whether at least one takes the call's trailing closure for certain. `true` without one.
        var takeClosure: Bool { (declared + undeclared).contains(where: \.takesClosure) }

        /// Whether it could also be something that nothing is known about, such as a variable.
        var includesUnknown = false

        var isEmpty: Bool { declared.isEmpty && undeclared.isEmpty }

        /// The effect that all of `declared` have, or `nil` if there is none or they differ.
        ///
        /// Ambiguous about *which* declaration but agreed about the answer is not an
        /// ambiguity worth withdrawing over — whichever the compiler picked, the effect
        /// is the same.
        var declaredEffect: Effect? {
            let effects = Set(declared.compactMap(\.effect))
            return effects.count == 1 ? effects.first : nil
        }
    }

    /// The functions that `callSite` could reach.
    ///
    /// Without a trailing closure, one that has the call's exact signature is taken before those that need
    /// a default value, as Swift does. A trailing closure has no label, so with one the
    /// signature says little, and every function that the closure can go to counts. Which one Swift
    /// takes depends on more than syntax shows, or than is worth copying: the closure's own type,
    /// `async`, `mutating`, access, availability and more.
    ///
    /// Functions inside other functions, and unavailable ones, only count if they declare an effect.
    /// - Parameter includesLocal: Whether those inside other functions do then.
    func callees(of callSite: CallSiteShape, includesLocal: Bool = true) -> Callees {
        guard let namesakes = namesakes[callSite.signature.name] else { return Callees() }
        return callees(
            of: callSite,
            declared: includesLocal ? namesakes.declared : namesakes.declared.filter { $0.function.reach != .local },
            undeclared: namesakes.undeclared.filter { $0.reach != .local && $0.reach != .unavailable },
            isPreferable: namesakes.preferableSignatures.contains(callSite.signature)
        )
    }

    /// - Parameter isPreferable: Whether one of `undeclared` has the call's signature, and Swift can
    ///   prefer it to others.
    private func callees(
        of callSite: CallSiteShape,
        declared: [(function: KnownFunction, effect: Effect)],
        undeclared: [KnownFunction],
        isPreferable: Bool = true
    ) -> Callees {
        let signature = callSite.signature
        let call = CallShape(callSite)
        func fitting(_ functions: [(function: KnownFunction, effect: Effect)]) -> [Callee] {
            functions.compactMap { Callee($0.function, effect: $0.effect, call: call, types: typeNames) }
        }
        func fitting(_ functions: [KnownFunction]) -> [Callee] {
            functions.compactMap { Callee($0, effect: nil, call: call, types: typeNames) }
        }

        if callSite.trailingClosureCount == 0 {
            let exact = declared.filter { $0.function.shape.signature == signature }
            if !exact.isEmpty { return Callees(declared: fitting(exact)) }
            if isPreferable, undeclared.contains(where: { $0.shape.signature == signature }) {
                return Callees(undeclared: fitting(undeclared.filter { $0.shape.signature == signature }))
            }
            let accepting = fitting(declared)
            return accepting.isEmpty ? Callees(undeclared: fitting(undeclared)) : Callees(declared: accepting)
        }

        let found = fitting(declared)
        let signatures = Set(found.map(\.function.shape.signature))
        return Callees(
            declared: found,
            undeclared: fitting(undeclared.filter { !signatures.contains($0.shape.signature) })
        )
    }

    /// The functions that `call`, whose shape is `callSite`, could reach. Unlike `callees(of:)`, this knows
    /// what is declared inside the function that the call is in.
    private func callees(of call: FunctionCallExprSyntax, _ callSite: CallSiteShape) -> Callees {
        guard let namesakes = namesakes[callSite.signature.name] else { return Callees() }
        let elsewhere = callees(of: callSite, includesLocal: false)
        guard let reference = call.calledExpression.as(DeclReferenceExprSyntax.self) else { return elsewhere }

        let meaning = LocalNameScope.meaning(of: reference)
        guard meaning.isValue || !meaning.functions.isEmpty else { return elsewhere }

        // One in a closure isn't in the table. Then nothing is known about it, unless an equal one is.
        let functions = Set(meaning.functions.map(KnownFunction.init))
        let declared = namesakes.declared.filter { functions.contains($0.function) }
        let undeclared = namesakes.undeclared.filter(functions.contains)
        var found = callees(of: callSite, declared: declared, undeclared: undeclared)
        found.includesUnknown = meaning.isValue || declared.count + undeclared.count < functions.count
        if meaning.isElsewhere {
            found.declared += elsewhere.declared
            found.undeclared += elsewhere.undeclared
        }
        return found
    }
}

// MARK: - What body inference takes from them

extension EffectSymbolTable {

    /// What is known about the function that a call reaches.
    enum CalleeAnswer {
        case inference(BodyInference)
        /// Authors gave the functions it could be different effects, so nothing else is asked.
        case authorsDisagree
        case unknown
    }

    /// What body inference takes from this table for `call`: the declared effect, or, with
    /// `includeUpward`, what bodies have shown so far.
    ///
    /// Functions that declare an effect come first if the call has no trailing closure. Else, if the call could be
    /// to one of several functions, the most unsafe effect counts. Unless that is
    /// `.nonIdempotent`, something has to be known about each signature. So from pass to pass, the
    /// result only rises, as what bodies show does.
    func answer(for call: FunctionCallExprSyntax, includeUpward: Bool) -> CalleeAnswer {
        guard let callSite = CallSiteShape.from(call: call) else { return .unknown }
        let callees = callees(of: call, callSite)

        var inferences: [BodyInference] = []
        if !callees.declared.isEmpty {
            guard let effect = callees.declaredEffect else { return .authorsDisagree }
            // The one anchor a human wrote. Everything that reaches a conclusion
            // through here, and only through here, is annotation-backed.
            let declared = BodyInference(effect: effect, depth: 0, anchor: .declared)
            let isAlone = callees.undeclared.isEmpty && !callees.includesUnknown && callees.takeClosure
            if effect == .nonIdempotent || isAlone { return .inference(declared) }
            inferences.append(declared)
        }
        guard includeUpward else { return .unknown }

        // Inherits whatever the prior pass established — an anchor is a property of the whole
        // chain, so a multi-hop result is only as clean as the step it stood on.
        if callees.isEmpty {
            // Known from its body, but not merged into this table.
            guard !isKnown(callSite.signature),
                  let upward = upwardInference(for: callSite.signature) else { return .unknown }
            return .inference(upward)
        }
        guard let inference = mostUnsafe(of: inferences, and: callees) else { return .unknown }
        return .inference(inference)
    }

    /// The most unsafe of `declared` and of what is known about the undeclared `callees`, or `nil` if too
    /// little is.
    private func mostUnsafe(of declared: [BodyInference], and callees: Callees) -> BodyInference? {
        let undeclared = callees.undeclared
        var inferences = declared + undeclared.filter(\.takesClosure).compactMap(inference(of:))
        if !inferences.contains(where: { $0.effect == .nonIdempotent }) {
            // A function that may not even take the closure can't be all there is to go by.
            guard callees.takeClosure, !callees.includesUnknown else { return nil }
            inferences += undeclared.filter { !$0.takesClosure }.compactMap(inference(of:))
            guard inferences.count == declared.count + undeclared.count else { return nil }
        }
        guard let first = inferences.first else { return nil }
        return inferences.dropFirst().reduce(first) { $0.merged(with: $1) }
    }

    /// What `callee`'s body showed. A default value isn't in the body, so if the call runs
    /// one that has code, no more than `.nonIdempotent` can be known.
    private func inference(of callee: Callee) -> BodyInference? {
        guard let found = upwardInference(for: callee.function.shape.signature) else { return nil }
        return found.effect == .nonIdempotent || !callee.runsDefaultValue ? found : nil
    }

    private func isKnown(_ signature: FunctionSignature) -> Bool {
        namesakes[signature.name]?.undeclared.contains { $0.shape.signature == signature } ?? false
    }
}
