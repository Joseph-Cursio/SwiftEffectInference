import SwiftSyntax

/// Whether a trailing closure can go to a parameter, as far as the parameter's written type says.
enum ClosureFit: Sendable, Hashable {
    /// A function type, optional or not.
    case closure
    /// A type known only by its name, and by that of the type or module written before it; see `TypeNames`.
    case named(String, base: String?)
    /// Any other type that isn't known to refuse a closure, such as `Any`.
    case other
    /// A type that no closure has.
    case never

    init(_ type: TypeSyntax) {
        switch type.as(TypeSyntaxEnum.self) {
        case .functionType:
            self = .closure

        case .attributedType(let attributed):
            let attributes = Set(attributed.attributes.compactMap {
                $0.as(AttributeSyntax.self)?.attributeName.trimmedDescription
            })
            if attributes.contains("autoclosure"), let function = attributed.baseType.as(FunctionTypeSyntax.self) {
                // There, the closure is the value that the parameter's own closure returns.
                self = Self(function.returnClause.type)
            } else if attributes.contains("escaping"), !attributes.contains("autoclosure") {
                // Only a function type can be, so a type known by name is one: `@escaping UIActionHandler`.
                self = .closure
            } else {
                self = Self(attributed.baseType)
            }

        case .optionalType, .implicitlyUnwrappedOptionalType, .someOrAnyType:
            self = type.wrapped.map(Self.init) ?? .other

        case .tupleType(let tuple):
            let only = tuple.elements.count == 1 ? tuple.elements.first : nil
            self = only.map { Self($0.type) } ?? .never

        case .arrayType, .dictionaryType, .metatypeType:
            self = .never

        case .identifierType(let identifier):
            self = Self(identifier)

        case .memberType(let member):
            let base = member.baseType
            let name = base.as(IdentifierTypeSyntax.self)?.name ?? base.as(MemberTypeSyntax.self)?.name
            self = .named(member.name.unquotedName, base: name?.unquotedName ?? "")

        default:
            self = .other
        }
    }

    private init(_ identifier: IdentifierTypeSyntax) {
        let name = identifier.name.unquotedName
        let argument = identifier.genericArgumentClause?.arguments.first?.argument.as(TypeSyntax.self)
        if name == "Optional", let argument {
            self = Self(argument)
        } else {
            self = .named(name, base: nil)
        }
    }
}

private extension TypeSyntax {

    /// The type that an optional or `some` or `any` type is written around.
    var wrapped: TypeSyntax? {
        self.as(OptionalTypeSyntax.self)?.wrappedType
            ?? self.as(ImplicitlyUnwrappedOptionalTypeSyntax.self)?.wrappedType
            ?? self.as(SomeOrAnyTypeSyntax.self)?.constraint
    }
}
