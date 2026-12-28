import SwiftSyntax

/// A function in an `EffectSymbolTable`, or a closure property that is called like one.
struct KnownFunction: Sendable, Hashable {

    /// Which calls the function is for.
    enum Reach: Sendable, Hashable {
        /// Any that fits.
        case anywhere
        /// Any that fits, but not before others: `@_disfavoredOverload`, a closure property, or a member of a type
        /// inside a function.
        case notPreferred
        /// Only those in the function that it is in.
        case local
        /// None: `@available(*, unavailable)`.
        case unavailable
    }

    /// What a parameter's type and default value say, which its shape doesn't.
    struct ParameterDetail: Sendable, Hashable {
        let closureFit: ClosureFit
        let defaultValue: DefaultValue
    }

    let shape: DeclarationShape
    /// One for each parameter.
    let details: [ParameterDetail]
    let reach: Reach

    init(_ declaration: FunctionDeclSyntax) {
        shape = .from(declaration: declaration)
        reach = declaration.reach
        details = declaration.signature.parameterClause.parameters.map { parameter in
            ParameterDetail(closureFit: ClosureFit(parameter.type), defaultValue: DefaultValue(parameter))
        }
    }

    /// A closure property, or `nil` if `property` isn't one, or is a function's own variable.
    init?(_ property: VariableDeclSyntax) {
        guard !isFunctionLocal(property), let found = DeclarationShape.from(declaration: property) else { return nil }
        let type = property.bindings.first?.typeAnnotation.flatMap { FunctionSignature.unwrapFunctionType($0.type) }
        shape = found
        // Without a type, the closure's own parameters often have none either.
        details = type?.parameters.map {
            ParameterDetail(closureFit: ClosureFit($0.type), defaultValue: .harmless)
        } ?? Self.unknownDetails(of: found)
        reach = .notPreferred
    }

    /// With no types to go by, a closure can go to any parameter.
    init(shape: DeclarationShape) {
        self.shape = shape
        details = Self.unknownDetails(of: shape)
        reach = .anywhere
    }

    private static func unknownDetails(of shape: DeclarationShape) -> [ParameterDetail] {
        shape.parameters.map { _ in ParameterDetail(closureFit: .closure, defaultValue: .harmless) }
    }
}
