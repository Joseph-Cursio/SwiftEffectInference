import SwiftSyntax

/// The standard library's `mutating` methods, matched by name.
///
/// Syntax can't tell `results.append(x)` from a call that only reads `results`, since `mutating` is written on the
/// declaration. These names are the exception: they are the standard library's own, and a type that reuses one nearly
/// always means the same by it. A mutating method under any other name, a package's own included, is not seen.
enum StdlibMutatingMethods {

    /// The expression `call` mutates, the `results` of `results.append(x)`, or `nil` when it is no call this knows.
    static func receiver(of call: FunctionCallExprSyntax) -> ExprSyntax? {
        guard let member = call.calledExpression.as(MemberAccessExprSyntax.self),
              let receiver = member.base, !isType(receiver) else { return nil }
        let name = member.declName.baseName.unquotedName
        if returningVoid.contains(name) {
            // Nothing can be called on `Void`: `first.append(second).sink { … }` is Combine's `append`, which returns
            // a new publisher.
            guard call.parent?.is(MemberAccessExprSyntax.self) != true else { return nil }
        } else if !returningAValue.contains(name) {
            return nil
        }
        return takesTheStdlibArguments(call, name: name) ? receiver : nil
    }

    /// `Value` in `Value.merge(lhs, rhs)`, going by its capital: a static function mutates no value it is called on.
    /// `Store.shared` is not one.
    private static func isType(_ receiver: ExprSyntax) -> Bool {
        receiver.referenceBaseName?.first?.isUppercase == true
    }

    /// Whether the arguments fit, for the names that other libraries give to methods that mutate nothing.
    private static func takesTheStdlibArguments(_ call: FunctionCallExprSyntax, name: String) -> Bool {
        let firstLabel = call.arguments.first?.label?.text
        switch name {
        case "merge", "write":
            // Not Combine's `merge(with:)`, nor `Data.write(to:)`.
            return call.arguments.first != nil && firstLabel == nil

        case "update":
            return firstLabel == "with"

        case "next":
            return call.arguments.isEmpty && call.trailingClosure == nil

        default:
            return true
        }
    }

    private static let returningVoid: Set<String> = [
        // Collections and strings.
        "append", "merge", "removeAll", "removeSubrange", "replace", "replaceSubrange", "reserveCapacity", "reverse",
        "shuffle", "sort", "swapAt", "trimPrefix", "write",
        // Sets.
        "formIntersection", "formSymmetricDifference", "formUnion", "subtract",
        // Numbers, `Bool` and `Hasher`.
        "addProduct", "combine", "formRemainder", "formSquareRoot", "formTruncatingRemainder", "negate", "round",
        "toggle",
    ]

    /// `insert` is here for `Set`'s, which says whether it inserted.
    private static let returningAValue: Set<String> = [
        "insert", "next", "partition", "popFirst", "popLast", "remove", "removeFirst", "removeLast", "removeValue",
        "update", "updateValue", "withContiguousMutableStorageIfAvailable", "withUnsafeMutableBufferPointer",
        "withUnsafeMutableBytes",
    ]
}
