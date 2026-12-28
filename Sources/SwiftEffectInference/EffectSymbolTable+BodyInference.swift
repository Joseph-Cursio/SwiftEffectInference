import SwiftSyntax

// MARK: - Body-based inference orchestration

extension EffectSymbolTable {

    /// Body inference whose heuristic resolver does not need the enclosing file.
    ///
    /// The import-aware form exists because some heuristics are gated on what a file imports
    /// (Fluent's `save`/`delete` only mean what they look like when `FluentKit` is in scope).
    /// A resolver that consults no imports has no use for the second parameter, and saying so
    /// is clearer than threading an ignored argument through every call site.
    public mutating func applyBodyInference(
        to sources: [SourceFileSyntax],
        multiHop: Bool = false,
        maxHops: Int = 5,
        wallClockBudget: Duration = .seconds(30),
        heuristicEffectForCall: @escaping (FunctionCallExprSyntax) -> Effect?
    ) {
        applyBodyInference(
            to: sources,
            multiHop: multiHop,
            maxHops: maxHops,
            wallClockBudget: wallClockBudget
        ) { call, _ in
            heuristicEffectForCall(call)
        }
    }

    /// Runs body-based upward inference across every source in `sources`,
    /// using the supplied resolver to classify un-annotated callees via
    /// `CallSiteEffectInferrer`-equivalent logic. Populates the upward
    /// inference cache.
    ///
    /// `multiHop: false` (default) is single-pass: each function's effect
    /// is computed from its callees' declared and heuristic-downward
    /// effects. `multiHop: true` iterates to fixed-point so callers of
    /// upward-inferred functions can themselves be inferred.
    ///
    /// A function is inferred `.pure` only once every file has been looked at, as
    /// it takes every function with its name. A pass that runs out of time
    /// adds none.
    public mutating func applyBodyInference(
        to sources: [SourceFileSyntax],
        multiHop: Bool = false,
        maxHops: Int = 5,
        wallClockBudget: Duration = .seconds(30),
        heuristicEffectForCall: (FunctionCallExprSyntax, SourceFileSyntax) -> Effect?
    ) {
        let deadline = ContinuousClock.now.advanced(by: wallClockBudget)

        runInferencePass(
            sources: sources,
            includeUpward: false,
            maxHops: maxHops,
            deadline: deadline,
            heuristicEffectForCall: heuristicEffectForCall
        )

        guard multiHop else { return }

        for _ in 0..<maxHops {
            if ContinuousClock.now >= deadline { return }
            let previous = upwardInferredEffects.mapValues { $0.effect }
            runInferencePass(
                sources: sources,
                includeUpward: true,
                maxHops: maxHops,
                deadline: deadline,
                heuristicEffectForCall: heuristicEffectForCall
            )
            let current = upwardInferredEffects.mapValues { $0.effect }
            if previous == current { return }
        }
    }

    private mutating func runInferencePass(
        sources: [SourceFileSyntax],
        includeUpward: Bool,
        maxHops: Int,
        deadline: ContinuousClock.Instant,
        heuristicEffectForCall: (FunctionCallExprSyntax, SourceFileSyntax) -> Effect?
    ) {
        // Held back until every file has been looked at.
        var pureBodies = BodyEffectInferrer.InferredBodies()
        for source in sources {
            if ContinuousClock.now >= deadline { return }
            let inferred = BodyEffectInferrer.inferBodies(in: source) { call in
                if let callSite = CallSiteShape.from(call: call) {
                    let sig = callSite.signature
                    if isWithdrawn(signature: sig) { return nil }
                    if let declared = effectInBodyInference(for: callSite) {
                        // The one anchor a human wrote. Everything that
                        // reaches a conclusion through here, and only
                        // through here, is annotation-backed.
                        return BodyInference(effect: declared, depth: 0, anchor: .declared)
                    }
                    if includeUpward, let upward = upwardInference(for: sig) {
                        // Inherits whatever the prior pass established —
                        // an anchor is a property of the whole chain, so a
                        // multi-hop result is only as clean as the step it
                        // stood on.
                        return upward
                    }
                }
                if let heuristic = heuristicEffectForCall(call, source) {
                    // A name or framework match. Correct often enough to be
                    // worth having and wrong often enough that a consumer
                    // must be able to decline it.
                    return BodyInference(effect: heuristic, depth: 0, anchor: .heuristic)
                }
                return nil
            }
            for (sig, result) in inferred.effects where result.effect != .pure {
                recordUpward(result, for: sig, maxHops: maxHops)
            }
            pureBodies.addPurity(of: inferred)
        }
        for (sig, result) in pureBodies.settled {
            recordUpward(result, for: sig, maxHops: maxHops)
        }
    }

    private mutating func recordUpward(
        _ inference: BodyInference,
        for signature: FunctionSignature,
        maxHops: Int
    ) {
        guard entriesBySignature[signature]?.effect == nil else { return }
        let capped = BodyInference(
            effect: inference.effect, depth: min(maxHops, inference.depth), anchor: inference.anchor
        )
        // Effects rise monotonically from pass to pass, and a long chain
        // established earlier isn't shrunk by a later, shorter one.
        upwardInferredEffects[signature] = upwardInferredEffects[signature]?.merged(with: capped) ?? capped
    }
}
