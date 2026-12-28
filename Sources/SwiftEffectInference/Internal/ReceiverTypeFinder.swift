import SwiftSyntax

/// Finds the type of a value from what its file says, without guessing: `.unknown` if the file doesn't say it.
final class ReceiverTypeFinder {

    /// Something that a name can stand for.
    struct Declaration: Equatable, Sendable {
        var type: WrittenType
        /// Whether others see a change to it, or may do: it is the caller's variable, or stored elsewhere.
        var isShared = false
        /// Whether it is a local variable that starts as an object made for it, as in `let box = Box()`.
        var isNew = false
        /// Whether it is a `let`, so that it can't stand for another object later.
        var isConstant = false

        static let unknown = Self(type: .unknown)
    }

    /// How many more expressions to look at. Declarations can be made from each other, in a circle if they are wrong.
    private var remaining = 100
    /// How many expressions the one being looked at is found through. Each takes some of the stack, and a thread
    /// other than the main one has little.
    private var depth = 0
    /// The file's types that have been looked for, by name: finding them takes a walk through the whole file.
    var typesByName: [String: [DeclaredType]] = [:]

    /// The type of the value that a method is called on, or `.unknown` also if others see a change to it.
    func receiverType(of expression: ExprSyntax) -> WrittenType {
        let type = type(of: expression)
        return type == .unknown || isShared(expression) ? .unknown : type
    }

    func type(of expression: ExprSyntax) -> WrittenType {
        guard remaining > 0, depth < 10 else { return .unknown }
        remaining -= 1
        depth += 1
        defer { depth -= 1 }

        switch expression.as(ExprSyntaxEnum.self) {
        case .arrayExpr, .dictionaryExpr, .stringLiteralExpr, .nilLiteralExpr:
            return literalType(expression)

        case .sequenceExpr(let sequence):
            return type(of: Array(sequence.elements))

        case .functionCallExpr(let call):
            return constructedType(call)

        case .subscriptCallExpr(let element):
            return type(of: element)

        case .memberAccessExpr(let member):
            return type(of: member)

        case .declReferenceExpr(let reference):
            return declaration(of: reference)?.type ?? .unknown

        default:
            return typeOfWrapped(expression)
        }
    }

    /// The type of `(list)`, `try load()`, `list?` and the like.
    private func typeOfWrapped(_ expression: ExprSyntax) -> WrittenType {
        switch expression.as(ExprSyntaxEnum.self) {
        case .tupleExpr(let tuple) where tuple.elements.count == 1:
            return tuple.elements.first.map { type(of: $0.expression) } ?? .unknown

        case .tryExpr(let attempt):
            let type = type(of: attempt.expression)
            let isOptional = attempt.questionOrExclamationMark?.tokenKind == .postfixQuestionMark
            return isOptional ? .collection("Optional", element: type.unwrapped) : type

        case .awaitExpr(let wait):
            return type(of: wait.expression)

        case .optionalChainingExpr(let optional):
            return type(of: optional.expression).unwrapped

        case .forceUnwrapExpr(let forced):
            return type(of: forced.expression).unwrapped

        default:
            return .unknown
        }
    }

    private func literalType(_ expression: ExprSyntax) -> WrittenType {
        if let array = expression.as(ArrayExprSyntax.self) {
            return .collection("Array", element: array.elements.first.map { type(of: $0.expression) } ?? .unknown)
        }
        if let dictionary = expression.as(DictionaryExprSyntax.self) {
            let value = dictionary.content.as(DictionaryElementListSyntax.self)?.first?.value
            return .collection("Dictionary", element: value.map(type(of:)) ?? .unknown)
        }
        return WrittenType(name: expression.is(StringLiteralExprSyntax.self) ? "String" : "Optional")
    }

    /// The type of `found ?? []`, `[1] + more` or `value as? [Int]`. Operators have no structure yet when
    /// they are parsed.
    private func type(of elements: [ExprSyntax]) -> WrittenType {
        if elements.count == 3, let cast = elements[1].as(UnresolvedAsExprSyntax.self),
           let target = elements[2].as(TypeExprSyntax.self) {
            let type = WrittenType(target.type)
            let isOptional = cast.questionOrExclamationMark?.tokenKind == .postfixQuestionMark
            return isOptional ? .collection("Optional", element: type) : type
        }
        let operators = Set(elements.enumerated().filter { !$0.offset.isMultiple(of: 2) }.map {
            $0.element.as(BinaryOperatorExprSyntax.self)?.operator.text
        })
        guard operators == ["??"] || operators == ["+"] else { return .unknown }
        for (position, element) in elements.enumerated() where position.isMultiple(of: 2) {
            let type = type(of: element)
            // Adding to a collection gives one of the same type. Other types can have their own `+`.
            if operators == ["+"], !type.isArrayOrString { continue }
            if type.unwrapped != .unknown { return type.unwrapped }
        }
        return .unknown
    }

    /// The type of `Queue()`, `[Int]()` or `Set<String>.init()`.
    private func constructedType(_ call: FunctionCallExprSyntax) -> WrittenType {
        var constructor = call.calledExpression
        if let member = constructor.as(MemberAccessExprSyntax.self) {
            guard let base = member.base, member.declName.baseName.text == "init" else { return .unknown }
            constructor = base
        }
        let type = WrittenType(namedBy: constructor)
        guard case .collection(let name, .unknown) = type, let first = call.arguments.first else { return type }
        return switch (name, first.label?.text) {
        case ("Array", "repeating"): .collection(name, element: self.type(of: first.expression))
        case ("Dictionary", "grouping"): .collection(name, element: WrittenType(name: "Array"))
        default: type
        }
    }

    private func type(of element: SubscriptCallExprSyntax) -> WrittenType {
        let arguments = Array(element.arguments)
        guard let key = arguments.first, key.label == nil else { return .unknown }
        let collection = type(of: element.calledExpression)
        if arguments.count == 2, arguments[1].label?.text == "default" {
            if case .collection("Dictionary", let value) = collection, value != .unknown { return value }
            return type(of: arguments[1].expression)
        }
        guard arguments.count == 1 else { return .unknown }
        return switch collection {
        // Optional, but nothing is called on it without unwrapping it.
        case .collection("Dictionary", let value): value
        case .collection("Array", let value): Self.isRange(key.expression) ? .unknown : value
        default: .unknown
        }
    }

    /// Whether an array gives a slice for `index`, and not an element.
    private static func isRange(_ index: ExprSyntax) -> Bool {
        index.tokens(viewMode: .sourceAccurate).contains { $0.text == "..." || $0.text == "..<" }
    }

    private func type(of member: MemberAccessExprSyntax) -> WrittenType {
        guard let base = member.base else { return .unknown }
        let name = member.declName.baseName.calleeName
        if base.as(DeclReferenceExprSyntax.self)?.baseName.tokenKind == .keyword(.self) {
            return ownProperty(name, around: Syntax(base)) ?? .unknown
        }
        guard case .named(let owner) = type(of: base) else { return .unknown }
        return property(name, ofType: owner, near: Syntax(base))?.type ?? .unknown
    }
}
