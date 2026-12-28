import SwiftSyntax

/// What a file says about a value's type, as far as it matters to a method called on the value.
indirect enum WrittenType: Equatable, Sendable {
    /// One of the standard library's, by its name.
    /// - Parameter element: The type of an array's or set's elements, a dictionary's values, or what an optional
    ///   wraps. `.unknown` if the file doesn't say.
    case collection(String, element: Self)
    /// Any other, by its name.
    case named(String)
    case unknown

    static let collectionNames: Set<String> = ["Array", "Set", "Dictionary", "String", "Optional"]

    /// - Parameter arguments: The generic arguments, if any are written.
    init(name: String, arguments: [Self] = []) {
        if Self.collectionNames.contains(name) {
            self = .collection(name, element: arguments.last ?? .unknown)
        } else {
            self = .named(name)
        }
    }

    init(_ type: TypeSyntax) {
        switch type.as(TypeSyntaxEnum.self) {
        case .arrayType(let array):
            self = .collection("Array", element: Self(array.element))

        case .dictionaryType(let dictionary):
            self = .collection("Dictionary", element: Self(dictionary.value))

        case .optionalType(let optional):
            self = .collection("Optional", element: Self(optional.wrappedType))

        case .implicitlyUnwrappedOptionalType(let optional):
            // Methods are called on what it wraps, with nothing written in between.
            self = Self(optional.wrappedType)

        case .attributedType(let attributed):
            self = Self(attributed.baseType)

        case .identifierType(let identifier):
            self.init(name: identifier.name.calleeName, arguments: Self.arguments(identifier.genericArgumentClause))

        default:
            self = .unknown
        }
    }

    /// The type that `expression` names, as in `[Int]()` or `Set<String>()`.
    init(namedBy expression: ExprSyntax) {
        switch expression.as(ExprSyntaxEnum.self) {
        case .arrayExpr(let array):
            self = .collection("Array", element: array.elements.first.map { Self(namedBy: $0.expression) } ?? .unknown)

        case .dictionaryExpr(let dictionary):
            let value = dictionary.content.as(DictionaryElementListSyntax.self)?.first?.value
            self = .collection("Dictionary", element: value.map(Self.init(namedBy:)) ?? .unknown)

        case .optionalChainingExpr(let optional):
            self = .collection("Optional", element: Self(namedBy: optional.expression))

        case .genericSpecializationExpr(let generic):
            guard let name = Self.typeName(generic.expression) else {
                self = .unknown
                return
            }
            self.init(name: name, arguments: Self.arguments(generic.genericArgumentClause))

        case .typeExpr(let type):
            self = Self(type.type)

        default:
            self = Self.typeName(expression).map { Self(name: $0) } ?? .unknown
        }
    }

    /// The type without the optional around it, if there is one.
    var unwrapped: Self {
        if case .collection("Optional", let element) = self { return element }
        return self
    }

    var isArrayOrString: Bool {
        if case .collection("Array", _) = self { return true }
        if case .collection("String", _) = self { return true }
        return false
    }

    /// The name in `expression` if it starts with a capital: that is all that tells `Queue()`
    /// from the call of a function, `makeQueue()`.
    private static func typeName(_ expression: ExprSyntax) -> String? {
        let name = expression.as(DeclReferenceExprSyntax.self)?.baseName.calleeName
        return name?.first?.isUppercase == true ? name : nil
    }

    private static func arguments(_ clause: GenericArgumentClauseSyntax?) -> [Self] {
        clause?.arguments.map { $0.argument.as(TypeSyntax.self).map(Self.init) ?? .unknown } ?? []
    }
}
