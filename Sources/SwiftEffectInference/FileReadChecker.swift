import SwiftSyntax

/// Detects a file read spelled `SomeType(contentsOf:)`, called or passed as a function.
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
/// An implicit `.init(contentsOf:)` is read as the type its context declares, worked out by
/// `ConstructionChecker.expectedTypes(of:)`. (In a default argument it is judged with the
/// parameter's type in front.)
///
/// **Not seen**: an implicit `.init(contentsOf:)` whose type that does not work out — a call's
/// argument, a closure's result, the operand of `as`, or an assignment to a local variable. It
/// stays pure rather than refuting on the label, because a collection of the package's own may
/// have an `init(contentsOf:)` too.
final class FileReadChecker: SourceAccurateSyntaxVisitor {

    /// Types whose `init(contentsOf:)` reads from a URL or path. `String` and
    /// `Data` are deliberately absent from `sideEffectMarkers` because naming
    /// them as bare tokens would refute nearly everything; naming them here is
    /// safe, because the match also requires the `contentsOf` label.
    ///
    /// These are the types of Foundation, AppKit and UIKit with that initializer, less three.
    /// `XMLParser` and `NSItemProvider` only keep the URL: each builds a value for a missing file.
    /// `NSAppleScript` is a side-effect marker by itself. Other frameworks' types are not listed.
    private static let fileReadingTypes: Set<String> = [
        "String", "Data", "AttributedString",
        "NSString", "NSMutableString", "NSData", "NSMutableData", "NSPurgeableData",
        "NSArray", "NSMutableArray", "NSDictionary", "NSMutableDictionary",
        "NSAttributedString", "NSMutableAttributedString", "NSTextStorage",
        "XMLDocument", "XMLDTD",
        "NSImage", "NSImageRep", "NSSound",
    ]

    /// The modules one of those types may be written behind.
    private static let modules: Set<String> = ["Foundation", "FoundationEssentials", "Swift", "AppKit", "UIKit"]

    /// What types a stored property an implicit `.init` is assigned to; empty without a table.
    private let facts: ConstructionFacts

    /// The first read seen, spelled as the diagnostic wants it —
    /// `"String(contentsOf:)"`.
    private(set) var fileRead: String?

    init(facts: ConstructionFacts) {
        self.facts = facts
        super.init()
    }

    override func visit(_ node: FunctionCallExprSyntax) -> SyntaxVisitorContinueKind {
        guard fileRead == nil,
              node.arguments.contains(where: { $0.label?.unquotedName == "contentsOf" }),
              let type = fileReadingType(constructedBy: node)
        else { return .visitChildren }
        fileRead = "\(type)(contentsOf:)"
        return .visitChildren
    }

    /// `urls.map(String.init(contentsOf:))` — the read as a value, called later.
    override func visit(_ node: MemberAccessExprSyntax) -> SyntaxVisitorContinueKind {
        guard fileRead == nil,
              node.declName.argumentNames?.arguments.contains(where: { $0.name.unquotedName == "contentsOf" }) == true,
              let type = Self.fileReadingType(constructedBy: ExprSyntax(node))
        else { return .visitChildren }
        fileRead = "\(type)(contentsOf:)"
        return .visitChildren
    }

    /// The file-reading type `call` constructs: the one its callee names, or for a base-less
    /// `.init(…)` the one its context declares.
    private func fileReadingType(constructedBy call: FunctionCallExprSyntax) -> String? {
        guard let member = call.calledExpression.as(MemberAccessExprSyntax.self), member.base == nil,
              member.declName.baseName.tokenKind == .keyword(.`init`)
        else { return Self.fileReadingType(constructedBy: call.calledExpression) }
        return ConstructionChecker(facts: facts).expectedTypes(of: Syntax(call))
            .lazy.compactMap(Self.fileReadingType(at:)).first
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
        return type.flatMap(ConstructionChecker.typeComponents(of:)).flatMap(fileReadingType(at:))
    }

    /// The file-reading type `path` names, bare or behind its module.
    private static func fileReadingType(at path: [String]) -> String? {
        guard let name = path.last,
              path.count == 1 || (path.count == 2 && modules.contains(path[0])),
              fileReadingTypes.contains(name)
        else { return nil }
        return name
    }
}
