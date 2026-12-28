import SwiftSyntax

// MARK: - What a name stands for

extension ReceiverTypeFinder {

    /// The nearest declaration of `reference` that it can see, or `nil` if the file has none.
    ///
    /// A file's own variables don't count, as what is done to them outlives the function.
    func declaration(of reference: DeclReferenceExprSyntax) -> Declaration? {
        declaration(of: reference.baseName.calleeName, at: reference.baseName)
    }

    private func declaration(of name: String, at token: TokenSyntax) -> Declaration? {
        var child = Syntax(token)
        var current = token.parent
        while let node = current, !node.is(SourceFileSyntax.self) {
            if let found = declaration(of: name, in: node, toward: child, at: token) { return found }
            child = node
            current = node.parent
        }
        return nil
    }

    /// What `node` itself declares as `name` for its part `child`.
    private func declaration(
        of name: String, in node: Syntax, toward child: Syntax, at token: TokenSyntax
    ) -> Declaration? {
        switch node.as(SyntaxEnum.self) {
        case .codeBlockItemList(let items):
            return LocalNameScope.isLocalBlock(items) ? declaration(of: name, in: items, before: child) : nil

        case .patternBindingList(let bindings):
            // `var list = [1], count = list.append(2)`
            return declaration(of: name, in: bindings.prefix { $0.id != child.id })

        case .functionDecl(let function):
            return child.id == function.body?.id ? parameter(name, in: function.signature.parameterClause) : nil

        case .initializerDecl(let initializer):
            return child.id == initializer.body?.id ? parameter(name, in: initializer.signature.parameterClause) : nil

        case .subscriptDecl(let subscriptDecl):
            return child.id == subscriptDecl.accessorBlock?.id
                ? parameter(name, in: subscriptDecl.parameterClause) : nil

        case .closureExpr(let closure):
            return child.id == closure.statements.id ? declaration(of: name, in: closure) : nil

        case .structDecl, .classDecl, .actorDecl, .extensionDecl:
            return ownProperty(name, of: node).map { Declaration(type: $0) }

        default:
            return conditionalDeclaration(of: name, in: node, toward: child, at: token)
        }
    }

    /// What a branch, loop or case declares.
    private func conditionalDeclaration(
        of name: String, in node: Syntax, toward child: Syntax, at token: TokenSyntax
    ) -> Declaration? {
        guard LocalNameScope.introduces(name, at: node, toward: child, reference: token) else { return nil }
        switch node.as(SyntaxEnum.self) {
        case .ifExpr(let branch):
            return declaration(of: name, in: branch.conditions, before: child.id == branch.body.id ? nil : token)

        case .whileStmt(let loop):
            return declaration(of: name, in: loop.conditions, before: child.id == loop.body.id ? nil : token)

        case .guardStmt(let guardStmt):
            return declaration(of: name, in: guardStmt.conditions, before: token)

        case .forStmt(let loop):
            // `for item in list` or `for var item in list`
            let pattern = loop.pattern.as(ValueBindingPatternSyntax.self)?.pattern ?? loop.pattern
            guard pattern.is(IdentifierPatternSyntax.self),
                  case let .collection(collection, element) = type(of: loop.sequence),
                  collection == "Array" || collection == "Set" else { return .unknown }
            return Declaration(type: element)

        default:
            return .unknown
        }
    }

    /// What the statements in `items` that come before `child` declare.
    private func declaration(
        of name: String, in items: CodeBlockItemListSyntax, before child: Syntax?
    ) -> Declaration? {
        for item in items {
            if item.id == child?.id { break }
            switch Syntax(item.item).as(SyntaxEnum.self) {
            case .variableDecl(let variable):
                if let found = declaration(of: name, in: variable.bindings) { return found }

            case .guardStmt(let guardStmt):
                if let found = declaration(of: name, in: guardStmt.conditions, before: nil) { return found }

            case .ifConfigDecl(let condition):
                let found = condition.clauses.compactMap { clause -> Declaration? in
                    guard case .statements(let inner)? = clause.elements else { return nil }
                    return declaration(of: name, in: inner, before: nil)
                }
                if let first = found.first {
                    return found.allSatisfy { $0 == first } ? first : .unknown
                }

            default:
                continue
            }
        }
        return nil
    }

    private func declaration(
        of name: String, in bindings: some Collection<PatternBindingSyntax>
    ) -> Declaration? {
        for binding in bindings {
            if let bound = binding.boundName {
                if bound == name { return declaration(binding) }
            } else if LocalNameScope.patternNames(Syntax(binding.pattern)).contains(name) {
                return .unknown
            }
        }
        return nil
    }

    /// What `conditions` bind to `name`: all of them, or only those that end before `token`.
    private func declaration(
        of name: String, in conditions: ConditionElementListSyntax, before token: TokenSyntax?
    ) -> Declaration? {
        let visible = conditions.prefix { condition in
            token.map { condition.endPosition <= $0.position } ?? true
        }
        for condition in visible.reversed() {
            switch condition.condition {
            case .optionalBinding(let binding):
                guard let pattern = binding.pattern.as(IdentifierPatternSyntax.self),
                      pattern.identifier.calleeName == name else { continue }
                if let annotation = binding.typeAnnotation { return Declaration(type: WrittenType(annotation.type)) }
                // `if var list` is short for `if var list = list`.
                let value = binding.initializer.map { type(of: $0.value) }
                    ?? declaration(of: name, at: pattern.identifier)?.type
                return Declaration(
                    type: value?.unwrapped ?? .unknown,
                    isNew: binding.initializer.map { isNewObject($0.value) } ?? false,
                    isConstant: binding.bindingSpecifier.tokenKind == .keyword(.let)
                )

            case .matchingPattern(let matching):
                if LocalNameScope.patternNames(Syntax(matching.pattern)).contains(name) { return .unknown }

            default:
                continue
            }
        }
        return nil
    }

    private func declaration(_ binding: PatternBindingSyntax) -> Declaration {
        let variable = binding.parent?.parent?.as(VariableDeclSyntax.self)
        return Declaration(
            type: type(of: binding),
            isNew: binding.initializer.map { isNewObject($0.value) } ?? false,
            isConstant: variable?.bindingSpecifier.tokenKind == .keyword(.let)
        )
    }

    private func parameter(_ name: String, in clause: FunctionParameterClauseSyntax) -> Declaration? {
        clause.parameters.first { ($0.secondName ?? $0.firstName).calleeName == name }.map {
            Self.declaration($0.type, isVariadic: $0.ellipsis != nil)
        }
    }

    private static func declaration(_ type: TypeSyntax, isVariadic: Bool) -> Declaration {
        let written = WrittenType(type)
        let specifiers = type.as(AttributedTypeSyntax.self)?.specifiers ?? []
        return Declaration(
            type: isVariadic ? .collection("Array", element: written) : written,
            isShared: specifiers.contains { $0.trimmedDescription == "inout" }
        )
    }

    /// What `closure` declares for its statements: its parameters, `$0`, and what it captures under a new name.
    private func declaration(of name: String, in closure: ClosureExprSyntax) -> Declaration? {
        switch closure.signature?.parameterClause {
        case .simpleInput(let names):
            if let position = names.map(\.name.calleeName).firstIndex(of: name) {
                return position == 0 ? accumulator(of: closure) : Self.closureParameter
            }

        case .parameterClause(let clause):
            let parameters = Array(clause.parameters)
            if let position = parameters.firstIndex(where: { ($0.secondName ?? $0.firstName).calleeName == name }) {
                if let type = parameters[position].type {
                    return Self.declaration(type, isVariadic: parameters[position].ellipsis != nil)
                }
                return position == 0 ? accumulator(of: closure) : Self.closureParameter
            }

        case nil:
            if name == "$0" { return accumulator(of: closure) }
        }
        let capture = closure.signature?.capture?.items.first { $0.name.calleeName == name }
        return capture?.initializer.map { Declaration(type: type(of: $0.value)) }
    }

    /// A closure's parameter without a type can be `inout`, as in `state.withLock { $0.append(1) }`.
    private static let closureParameter = Declaration(type: .unknown, isShared: true)

    /// The first parameter of a closure without a type for it. It is known for `reduce(into: [])`, where it is the
    /// call's own value.
    private func accumulator(of closure: ClosureExprSyntax) -> Declaration {
        let call = closure.parent?.as(FunctionCallExprSyntax.self)
            ?? closure.parent?.parent?.parent?.as(FunctionCallExprSyntax.self)
        guard let call, let first = call.arguments.first, first.label?.text == "into",
              call.calledExpression.as(MemberAccessExprSyntax.self)?.declName.baseName.text == "reduce"
        else { return Self.closureParameter }
        return Declaration(type: type(of: first.expression))
    }
}
