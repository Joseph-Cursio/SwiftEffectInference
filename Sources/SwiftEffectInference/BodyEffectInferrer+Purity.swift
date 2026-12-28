import SwiftSyntax

// MARK: - Which signatures are pure

extension BodyEffectInferrer {

    /// What the bodies in one file give, before it is settled which signatures are
    /// `.pure`. That takes every body a call could reach, and other files can have
    /// some.
    struct InferredBodies {
        /// The lub of the bodies with each signature that have an effect.
        private(set) var effects: [FunctionSignature: BodyInference] = [:]

        /// The names of functions that aren't pure, or that nothing says are.
        ///
        /// Names, not signatures: a call can leave out labels that the declaration
        /// has, for a default value, a variadic or a trailing closure.
        private(set) var notPure: Set<String> = []

        /// The effects, once no more bodies are to come: `.pure` only where every
        /// body a call could reach is.
        var settled: [FunctionSignature: BodyInference] {
            effects.filter { signature, inference in
                inference.effect != .pure || !notPure.contains(signature.name)
            }
        }

        /// Adds what one body gives, `nil` for a body that has no effect.
        mutating func add(_ inference: BodyInference?, for signature: FunctionSignature) {
            if inference?.effect != .pure { notPure.insert(signature.name) }
            guard let inference else { return }
            effects[signature] = effects[signature]?.merged(with: inference) ?? inference
        }

        /// Adds functions that aren't pure and whose bodies aren't looked at.
        mutating func addNotPure(named names: some Sequence<String>) {
            notPure.formUnion(names)
        }

        /// Adds what another file says about which signatures are `.pure`.
        mutating func addPurity(of other: Self) {
            notPure.formUnion(other.notPure)
            for (signature, inference) in other.effects where inference.effect == .pure {
                add(inference, for: signature)
            }
        }
    }
}
