import SwiftSyntax

/// Detects a file read spelled `SomeType(contentsOf:)`.
///
/// `contentsOf` cannot be matched as a bare token: it is the argument label of
/// `append(contentsOf:)` and `insert(contentsOf:)`, so a token match refutes
/// every pure function that appends one collection to another. Matching the
/// *callee* separates them — `String(contentsOf: url)` names a file-reading
/// type, `array.append(contentsOf: other)` does not.
///
/// The type is the same one after `Foundation.` or `Swift.`, and before `.init`, so
/// those are read too. Behind any other base it is another type that shares the
/// name: `Other.Data(contentsOf:)`.
///
/// **Not seen**, because the call names no type: an implicit `.init(contentsOf:)`,
/// except in a default argument, which is judged with its parameter's type in front.
/// Nor is `Data.init(contentsOf:)` passed as a function, which is not a call.
final class FileReadChecker: SourceAccurateSyntaxVisitor {

    /// Types whose `init(contentsOf:)` reads from a URL or path. `String` and
    /// `Data` are deliberately absent from `sideEffectMarkers` because naming
    /// them as bare tokens would refute nearly everything; naming them here is
    /// safe, because the match also requires the `contentsOf` label.
    private static let fileReadingTypes: Set<String> = [
        "String", "Data", "NSString", "NSData", "NSDictionary", "NSArray"
    ]

    /// The modules one of those types may be written behind.
    private static let modules: Set<String> = ["Foundation", "Swift"]

    /// The first read seen, spelled as the diagnostic wants it —
    /// `"String(contentsOf:)"`.
    private(set) var fileRead: String?

    override func visit(_ node: FunctionCallExprSyntax) -> SyntaxVisitorContinueKind {
        guard fileRead == nil,
              node.arguments.contains(where: { $0.label?.unquotedName == "contentsOf" }),
              let type = Self.fileReadingType(constructedBy: node.calledExpression)
        else { return .visitChildren }
        fileRead = "\(type)(contentsOf:)"
        return .visitChildren
    }

    /// The file-reading type `callee` constructs, without its module: `Data` for `Data`,
    /// `Foundation.Data`, `Data.init` and `Data.self.init`.
    private static func fileReadingType(constructedBy callee: ExprSyntax) -> String? {
        var type: ExprSyntax? = callee
        for suffix in [Keyword.`init`, .`self`] {
            if let member = type?.as(MemberAccessExprSyntax.self),
               member.declName.baseName.tokenKind == .keyword(suffix) {
                type = member.base
            }
        }
        guard let type, let path = ConstructionChecker.typeComponents(of: type), let name = path.last,
              path.count == 1 || (path.count == 2 && modules.contains(path[0])),
              fileReadingTypes.contains(name)
        else { return nil }
        return name
    }
}
