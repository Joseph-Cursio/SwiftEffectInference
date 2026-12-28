import SwiftSyntax

/// A property as it is written in a type.
struct DeclaredVariable {
    let variable: VariableDeclSyntax
    let binding: PatternBindingSyntax

    var isStatic: Bool {
        variable.modifiers.contains { ["static", "class"].contains($0.name.text) }
    }

    /// Whether a change to it isn't a change to the value that has it, as with `@Binding var text: String`.
    var isStoredElsewhere: Bool {
        hasWrapper || hasNonmutatingSetter
    }

    /// Property wrappers have a name with a capital, unlike `@available` or `@objc`.
    private var hasWrapper: Bool {
        variable.attributes.contains { element in
            let name = element.as(AttributeSyntax.self)?.attributeName.trimmedDescription
            return name != "MainActor" && name?.first?.isUppercase == true
        }
    }

    private var hasNonmutatingSetter: Bool {
        guard case .accessors(let accessors)? = binding.accessorBlock?.accessors else { return false }
        return accessors.contains { $0.modifier?.name.tokenKind == .keyword(.nonmutating) }
    }
}
