import SwiftSyntax

/// What an unqualified name that is called means in the functions around it.
struct LocalMeaning {
    /// Functions that it can be.
    var functions: [FunctionDeclSyntax] = []
    /// Whether it can be a value, such as a parameter or a variable.
    var isValue = false
    /// Whether it can also be something that isn't local.
    var isElsewhere = true
}

extension LocalNameScope {

    /// What `reference` means, going outward from it to the first declaration that is certainly it.
    ///
    /// Unlike `declares(_:visibleAt:asType:root:)`, this also gives what is only perhaps meant: a declaration in an
    /// `#if`, and one outside a type that is itself inside a function, as the type can have a member of that name.
    static func meaning(of reference: DeclReferenceExprSyntax) -> LocalMeaning {
        let name = reference.baseName.bareName
        var meaning = LocalMeaning()
        var isInType = false
        var child = Syntax(reference)
        var current = reference.parent
        while let node = current, !node.is(SourceFileSyntax.self) {
            let found = declarations(of: name, at: node, toward: child, reference: reference.baseName)
            meaning.functions += found.functions
            if found.isValue { meaning.isValue = true }
            if !found.isElsewhere, !isInType {
                meaning.isElsewhere = false
                return meaning
            }
            if isTypeBoundary(node) { isInType = true }
            child = node
            current = node.parent
        }
        return meaning
    }

    private static func declarations(
        of name: String, at node: Syntax, toward child: Syntax, reference: TokenSyntax
    ) -> LocalMeaning {
        // `let run = makeRunner(), result = run()`
        if let bindings = node.as(PatternBindingListSyntax.self) {
            let earlier = bindings.prefix { $0.id != child.id }
            let isValue = earlier.contains { patternNames(Syntax($0.pattern)).contains(name) }
            return LocalMeaning(isValue: isValue, isElsewhere: !isValue)
        }
        guard let items = node.as(CodeBlockItemListSyntax.self), isLocalBlock(items) else {
            let isValue = introduces(name, at: node, toward: child, reference: reference)
            return LocalMeaning(isValue: isValue, isElsewhere: !isValue)
        }
        let functions = items.compactMap { $0.item.as(FunctionDeclSyntax.self) }.filter { $0.name.bareName == name }
        let isValue = functions.isEmpty && introduces(name, at: node, toward: child, reference: reference)
        var meaning = LocalMeaning(
            functions: functions, isValue: isValue, isElsewhere: functions.isEmpty && !isValue
        )
        for item in items where item.id != child.id {
            guard let condition = item.item.as(IfConfigDeclSyntax.self) else { continue }
            for case .statements(let inner)? in condition.clauses.map(\.elements) {
                // From one after the statements, all of them can be seen.
                let conditional = declarations(of: name, at: Syntax(inner), toward: Syntax(item), reference: reference)
                meaning.functions += conditional.functions
                if conditional.isValue { meaning.isValue = true }
            }
        }
        return meaning
    }
}
