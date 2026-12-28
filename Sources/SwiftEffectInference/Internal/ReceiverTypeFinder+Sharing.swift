import SwiftSyntax

// MARK: - Whose value it is

extension ReceiverTypeFinder {

    /// Whether others see a change to `expression`, or may do: it is or is a part of the caller's variable, a file's
    /// variable, or an object that the function hasn't made.
    ///
    /// The properties of the type that the function is in count as its own.
    func isShared(_ expression: ExprSyntax) -> Bool {
        var current = expression
        while true {
            switch current.as(ExprSyntaxEnum.self) {
            case .declReferenceExpr(let reference):
                guard !Self.isSelf(current), let declaration = declaration(of: reference) else { return true }
                return declaration.isShared

            case .memberAccessExpr(let member):
                guard let base = member.base else { return true }
                let name = member.declName.baseName.calleeName
                if Self.isSelf(base) { return ownProperty(name, around: Syntax(base)) == nil }
                if !isStored(name, in: base) { return true }
                current = base

            default:
                // The result of `list ?? []` is nobody's yet.
                guard let whole = Self.whole(of: current) else { return type(of: current) == .unknown }
                // A class can have a subscript of its own.
                if current.is(SubscriptCallExprSyntax.self), isOthersObject(whole) { return true }
                current = whole
            }
        }
    }

    /// The value that `expression` is an element of, or that it unwraps.
    private static func whole(of expression: ExprSyntax) -> ExprSyntax? {
        switch expression.as(ExprSyntaxEnum.self) {
        case .subscriptCallExpr(let element): element.calledExpression
        case .optionalChainingExpr(let optional): optional.expression
        case .forceUnwrapExpr(let forced): forced.expression
        case .tupleExpr(let tuple) where tuple.elements.count == 1: tuple.elements.first?.expression
        default: nil
        }
    }

    /// Whether a change to the property `name` of `owner` is a change to `owner` and to nothing else.
    private func isStored(_ name: String, in owner: ExprSyntax) -> Bool {
        guard case .named(let typeName) = type(of: owner) else { return false }
        switch DeclaredType.kind(of: types(named: typeName, near: Syntax(owner))) {
        case .value: return property(name, ofType: typeName, near: Syntax(owner))?.isShared == false
        case .object: return !isOthersObject(owner)
        case .unknown: return declaration(in: owner)?.isNew == true
        }
    }

    /// Whether `expression` is an object, by its type in this file, that the function hasn't made or that a
    /// variable may no longer stand for.
    private func isOthersObject(_ expression: ExprSyntax) -> Bool {
        guard case .named(let typeName) = type(of: expression),
              DeclaredType.kind(of: types(named: typeName, near: Syntax(expression))) == .object else { return false }
        let declaration = declaration(in: expression)
        return declaration?.isNew != true || declaration?.isConstant != true
    }

    private func declaration(in expression: ExprSyntax) -> Declaration? {
        expression.as(DeclReferenceExprSyntax.self).flatMap { declaration(of: $0) }
    }

    /// Whether `value` is an object or value that is made there, as in `Box()` or `try Box.init(1)`.
    func isNewObject(_ value: ExprSyntax) -> Bool {
        if let attempt = value.as(TryExprSyntax.self) { return isNewObject(attempt.expression) }
        if let wait = value.as(AwaitExprSyntax.self) { return isNewObject(wait.expression) }
        guard let call = value.as(FunctionCallExprSyntax.self), case .named = type(of: ExprSyntax(call)) else {
            return false
        }
        return true
    }

    private static func isSelf(_ expression: ExprSyntax) -> Bool {
        expression.as(DeclReferenceExprSyntax.self)?.baseName.tokenKind == .keyword(.self)
    }
}
