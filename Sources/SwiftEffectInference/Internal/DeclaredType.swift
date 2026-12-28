import SwiftSyntax

/// A type's declaration or an extension of one.
struct DeclaredType {
    enum Kind {
        /// A struct or enum, whose values are copied.
        case value
        /// A class or actor, or a protocol, which can be one.
        case object
        /// The file only has extensions of it, or nothing.
        case unknown
    }

    let node: Syntax
    let name: String
    let members: MemberBlockItemListSyntax

    init?(_ node: Syntax) {
        guard let group = node.asProtocol(DeclGroupSyntax.self), let last = Self.path(declaredBy: node)?.last else {
            return nil
        }
        self.node = node
        name = last
        members = group.memberBlock.members
    }

    /// What `types` are, `.object` if only some of them are.
    static func kind(of types: [Self]) -> Kind {
        let kinds = types.map(\.node.kind).filter { $0 != .extensionDecl }
        if kinds.isEmpty { return .unknown }
        return kinds.allSatisfy { $0 == .structDecl || $0 == .enumDecl } ? .value : .object
    }

    static func all(called name: String, inFileOf node: Syntax) -> [Self] {
        guard let file = node.root.as(SourceFileSyntax.self) else { return [] }
        var types: [Self] = []
        for statement in file.statements { collect(name, from: Syntax(statement.item), into: &types) }
        return types
    }

    /// Adds `declaration` to `types` if it is a type called `name`, and the types that are declared in it.
    private static func collect(_ name: String, from declaration: Syntax, into types: inout [Self]) {
        switch declaration.kind {
        case .structDecl, .classDecl, .actorDecl, .enumDecl, .extensionDecl, .protocolDecl:
            guard let type = Self(declaration) else { return }
            if type.name == name { types.append(type) }
            for member in type.members { collect(name, from: Syntax(member.decl), into: &types) }

        case .ifConfigDecl:
            for clause in declaration.as(IfConfigDeclSyntax.self)?.clauses ?? [] {
                for inner in declarations(in: clause) { collect(name, from: inner, into: &types) }
            }

        default:
            return
        }
    }

    private static func declarations(in clause: IfConfigClauseSyntax) -> [Syntax] {
        switch clause.elements {
        case .decls(let members): members.map { Syntax($0.decl) }
        case .statements(let statements): statements.map { Syntax($0.item) }
        default: []
        }
    }

    /// The names of the type that `node` declares or extends and of those around it, or `nil` if it is declared in
    /// a function: `["Kit", "Report"]` for `extension Kit.Report` and for a `Report` in `Kit`.
    static func path(of node: Syntax) -> [String]? {
        var path: [String] = []
        var current: Syntax? = node
        while let ancestor = current {
            if ancestor.is(CodeBlockSyntax.self) || ancestor.is(ClosureExprSyntax.self)
                || ancestor.is(AccessorBlockSyntax.self) { return nil }
            path = (Self.path(declaredBy: ancestor) ?? []) + path
            current = ancestor.parent
        }
        return path
    }

    private static func path(declaredBy node: Syntax) -> [String]? {
        if let type = node.as(ExtensionDeclSyntax.self)?.extendedType { return path(in: type) }
        guard node.isProtocol(DeclGroupSyntax.self) else { return nil }
        return node.asProtocol(NamedDeclSyntax.self).map { [$0.name.calleeName] }
    }

    private static func path(in type: TypeSyntax) -> [String]? {
        if let identifier = type.as(IdentifierTypeSyntax.self) { return [identifier.name.calleeName] }
        guard let member = type.as(MemberTypeSyntax.self), let base = path(in: member.baseType) else { return nil }
        return base + [member.name.calleeName]
    }
}
