import SwiftSyntax

/// A function that a call could reach.
struct Callee {
    let function: KnownFunction
    /// The effect that its author declared.
    let effect: Effect?
    /// Whether a trailing closure of the call can go to the function for certain, and not only
    /// if a type that isn't known turns out to be a function type. `true` without one.
    let takesClosure: Bool
    /// Whether the call may run code of a default value, for a parameter it leaves out.
    let runsDefaultValue: Bool

    /// `nil` if `call` doesn't fit `function`.
    init?(_ function: KnownFunction, effect: Effect?, call: CallShape, types: TypeNames) {
        let parameters = function.shape.parameters
        self.function = function
        self.effect = effect
        var given: Set<Int>
        if call.trailing.isEmpty {
            guard call.reaches(parameters) else { return nil }
            given = Set(call.positions(in: parameters, closure: nil))
            takesClosure = true
        } else {
            let possible = call.closurePositions(in: parameters).filter {
                types.takesClosure(function.details[$0].closureFit) != .never
            }
            guard let first = possible.first else { return nil }
            given = Set(call.positions(in: parameters, closure: first))
            // Swift 6 gives the closure to the first parameter that takes one, and Swift 5 can prefer a later one.
            if possible.count > 1 { given.subtract(possible) }
            takesClosure = possible.contains { types.takesClosure(function.details[$0].closureFit) == .yes }
        }
        runsDefaultValue = function.details.enumerated().contains { position, detail in
            guard !given.contains(position) else { return false }
            return switch detail.defaultValue {
            case .harmless: false
            case .name: types.takesClosure(detail.closureFit) != .never
            case .code: true
            }
        }
    }
}
