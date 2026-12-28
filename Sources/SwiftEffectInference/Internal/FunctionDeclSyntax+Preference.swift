import SwiftSyntax

extension FunctionDeclSyntax {

    /// Whether Swift can prefer this function to another that a call fits less exactly,
    /// as far as its syntax says.
    ///
    /// Not if it is inside another function, where few calls can reach it, nor if it is
    /// marked `@available(*, unavailable)` or `@_disfavoredOverload`.
    var canBePreferred: Bool {
        !isInsideFunction(self) && !attributes.contains { element in
            guard let attribute = element.as(AttributeSyntax.self) else { return false }
            return switch attribute.attributeName.trimmedDescription {
            case "_disfavoredOverload": true
            case "available": attribute.isUnavailableEverywhere
            default: false
            }
        }
    }
}

private extension AttributeSyntax {

    /// Whether this is `@available(*, unavailable)`, with or without a message or a new name.
    var isUnavailableEverywhere: Bool {
        guard case .availability(let arguments) = arguments else { return false }
        let words = arguments.map(\.argument.trimmedDescription)
        return words.first == "*" && words.contains("unavailable")
    }
}
