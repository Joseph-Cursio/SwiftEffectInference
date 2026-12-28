import SwiftSyntax

// MARK: - Properties

extension ReceiverTypeFinder {

    /// The type of the property `name` of the types around `node`, or `nil` if none has it in this file.
    func ownProperty(_ name: String, around node: Syntax) -> WrittenType? {
        var current = node.parent
        while let ancestor = current {
            if let type = ownProperty(name, of: ancestor) { return type }
            current = ancestor.parent
        }
        return nil
    }

    /// The type of the property `name` of `type`, if that is a type or an extension of one: declared there, or
    /// elsewhere in the file. An enum has no stored properties.
    func ownProperty(_ name: String, of type: Syntax) -> WrittenType? {
        guard !type.is(EnumDeclSyntax.self), let declaration = DeclaredType(type) else { return nil }
        if let found = property(name, in: [declaration], includingStatic: true) { return found.type }
        guard let path = DeclaredType.path(of: type) else { return nil }
        let others = types(called: declaration.name, inFileOf: type).filter {
            DeclaredType.path(of: $0.node) == path
        }
        return property(name, in: others, includingStatic: true)?.type
    }

    /// The property `name` of the types called `typeName` in the file that `node` is in.
    func property(_ name: String, ofType typeName: String, near node: Syntax) -> Declaration? {
        property(name, in: types(named: typeName, near: node), includingStatic: false)
    }

    /// The property `name` of `types`. Its type is `.unknown` if they don't agree on it.
    private func property(_ name: String, in types: [DeclaredType], includingStatic: Bool) -> Declaration? {
        let found = types.flatMap { variables(name, in: $0.members) }.filter { includingStatic || !$0.isStatic }
        guard let first = found.first else { return nil }
        let type = type(of: first.binding)
        return Declaration(
            type: found.dropFirst().allSatisfy { self.type(of: $0.binding) == type } ? type : .unknown,
            isShared: found.contains(where: \.isStoredElsewhere)
        )
    }

    /// The declarations of `name` in `members`, those in an `#if` included.
    private func variables(_ name: String, in members: MemberBlockItemListSyntax) -> [DeclaredVariable] {
        members.flatMap { member -> [DeclaredVariable] in
            if let variable = member.decl.as(VariableDeclSyntax.self) {
                return variable.bindings.first { $0.boundName == name }.map {
                    [DeclaredVariable(variable: variable, binding: $0)]
                } ?? []
            }
            guard let condition = member.decl.as(IfConfigDeclSyntax.self) else { return [] }
            return condition.clauses.flatMap { clause -> [DeclaredVariable] in
                guard case .decls(let inner)? = clause.elements else { return [] }
                return variables(name, in: inner)
            }
        }
    }

    /// The types that `name` can stand for at `node`, as far as they are in the same file.
    func types(named name: String, near node: Syntax) -> [DeclaredType] {
        var current = node.parent
        while let ancestor = current {
            if name == "Self", let type = DeclaredType(ancestor) { return types(called: type.name, inFileOf: node) }
            let parameters = ancestor.asProtocol(WithGenericParametersSyntax.self)?.genericParameterClause?.parameters
            if parameters?.contains(where: { $0.name.calleeName == name }) == true { return [] }
            current = ancestor.parent
        }
        return types(called: name, inFileOf: node)
    }

    private func types(called name: String, inFileOf node: Syntax) -> [DeclaredType] {
        if let known = typesByName[name] { return known }
        let types = DeclaredType.all(called: name, inFileOf: node)
        typesByName[name] = types
        return types
    }

    /// The type of the one variable that `binding` declares.
    func type(of binding: PatternBindingSyntax) -> WrittenType {
        if let annotation = binding.typeAnnotation { return WrittenType(annotation.type) }
        if let initializer = binding.initializer { return type(of: initializer.value) }
        // `var first, second: [Int]` has the type of both after the last.
        let following = binding.parent?.as(PatternBindingListSyntax.self)?.drop { $0.id != binding.id }.dropFirst()
        let next = following?.first { $0.typeAnnotation != nil || $0.initializer != nil }
        return next?.typeAnnotation.map { WrittenType($0.type) } ?? .unknown
    }
}
