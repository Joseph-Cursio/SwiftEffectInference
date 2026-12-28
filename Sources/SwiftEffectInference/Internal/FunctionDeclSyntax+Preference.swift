import SwiftSyntax

extension FunctionDeclSyntax {

    /// Which calls this function is for, as far as its syntax says.
    var reach: KnownFunction.Reach {
        if parent?.is(CodeBlockItemSyntax.self) == true, isInsideFunction(self) { return .local }
        let attributes = attributes.compactMap { $0.as(AttributeSyntax.self) }
        if attributes.contains(where: \.isUnavailableEverywhere) { return .unavailable }
        let isDisfavored = attributes.contains { $0.attributeName.trimmedDescription == "_disfavoredOverload" }
        return isDisfavored || isInsideFunction(self) ? .notPreferred : .anywhere
    }
}

private extension AttributeSyntax {

    /// Whether this is `@available(*, unavailable)`, with or without a message or a new name.
    var isUnavailableEverywhere: Bool {
        guard attributeName.trimmedDescription == "available",
              case .availability(let arguments) = arguments else { return false }
        let words = arguments.map(\.argument.trimmedDescription)
        return words.first == "*" && words.contains("unavailable")
    }
}
