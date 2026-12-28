import SwiftSyntax

/// What the files of an `EffectSymbolTable` say about the names of types.
struct TypeNames: Sendable {
    private var aliases: [String: Set<ClosureFit>] = [:]
    /// Structs, classes, enums, actors and protocols. No closure is or conforms to one.
    private var declared: Set<String> = []
    /// Generic parameters and associated types, which can be anything.
    private var placeholders: Set<String> = []

    mutating func insert(alias: String, for type: TypeSyntax) {
        aliases[alias, default: []].insert(ClosureFit(type))
    }

    mutating func insert(declared type: some DeclGroupSyntax & NamedDeclSyntax) {
        declared.insert(type.name.unquotedName)
    }

    mutating func insert(placeholder name: String) {
        placeholders.insert(name)
    }

    mutating func formUnion(_ other: Self) {
        aliases.merge(other.aliases) { $0.union($1) }
        declared.formUnion(other.declared)
        placeholders.formUnion(other.placeholders)
    }

    /// Whether a parameter with `fit` takes a closure.
    func takesClosure(_ fit: ClosureFit) -> Answer {
        takesClosure(fit, without: [])
    }

    /// Types of the standard library and Foundation, unless a file has an alias with the name.
    private static let valueTypes = TypeShapeCollector.rawValueTypes.union([
        "Array", "Bool", "Data", "Date", "Dictionary", "Duration", "Result", "Set", "TimeInterval", "URL", "UUID",
    ])

    enum Answer: Sendable {
        case yes
        case perhaps
        case never
    }

    /// - Parameter seen: The aliases on the way here, which can name each other in code that is wrong.
    private func takesClosure(_ fit: ClosureFit, without seen: Set<String>) -> Answer {
        switch fit {
        case .closure:
            return .yes

        case .never:
            return .never

        case .other:
            return .perhaps

        case let .named(name, base):
            if placeholders.contains(name) || seen.contains(name) { return .perhaps }
            var answers = Set((aliases[name] ?? []).map { takesClosure($0, without: seen.union([name])) })
            if declared.contains(name) || Self.valueTypes.contains(name) { answers.insert(.never) }
            // The name can mean different things in different places.
            guard answers.count == 1, let answer = answers.first else { return .perhaps }
            // `Kit.Handler` can be a library's, and not the `Handler` that is known. Without a base, the name is
            // taken to be the known type's, even if that is inside another: `Stage` in `Query` is `Query.Stage`.
            if answer == .never, let base, base != "Self", !declared.contains(base) { return .perhaps }
            return answer
        }
    }
}
