import SwiftSyntax

extension PurityInferrer {

    /// Whether `token` is a `current` written without a base, as in `{ .current }`,
    /// `let cal: Calendar = .current` or `formatter.locale = .current` (#42). A contextual type
    /// supplies `Calendar`, `Locale` or `TimeZone` there as it supplies `Date` for `.now`, and the
    /// type is often written nowhere a syntactic reader can see. A package type's static `current`
    /// is refuted along with the library's, the sound direction, though it may be a constant.
    ///
    /// One exception: a default value judged with its declared type, a parameter's or a stored
    /// property's. There the type is written, so `.current` is read with it in front:
    /// `calendar: Calendar = .current` is `Calendar.current`, and `env: Environment = .current`
    /// reads nothing this oracle knows. A closure in such a default is a body, and refutes.
    ///
    /// Not in a `case` pattern either, `case .current:` or `if case .current(let x) = mode`, which
    /// matches an enum's case. Measured over 68,313 functions in the sibling repositories, the
    /// rule refutes 10 more, each passing `environment: .current`, which reads the Swift version
    /// the process detects. Before patterns were left out, `case .current:` was an eleventh.
    static func isBaseLessCurrent(_ token: TokenSyntax, within root: Syntax) -> Bool {
        token.unquotedName == "current" && isBaseLessMember(token) && !isCasePattern(token)
            && !isJudgedWithItsType(token, within: root)
    }

    /// Whether the member `token` names is a `case` pattern, called or not: `case .current:`.
    static func isCasePattern(_ token: TokenSyntax) -> Bool {
        guard let member = token.parent?.parent?.as(MemberAccessExprSyntax.self) else { return false }
        let matched = member.parent?.as(FunctionCallExprSyntax.self).map(Syntax.init) ?? Syntax(member)
        return matched.parent?.is(ExpressionPatternSyntax.self) == true
    }

    /// Whether `token` is in a default value judged with its declared type, and not in a closure
    /// there: `root` is a parameter's default or an annotated stored property's initial value,
    /// scanned on its own, as `refutingDefaultArgument(_:)` and `RawDeclaration.judge` scan them.
    static func isJudgedWithItsType(_ token: TokenSyntax, within root: Syntax) -> Bool {
        guard let clause = root.parent?.as(InitializerClauseSyntax.self),
              clause.parent?.is(FunctionParameterSyntax.self) == true
                || clause.parent?.as(PatternBindingSyntax.self)?.typeAnnotation != nil else { return false }
        var node = token.parent
        while let ancestor = node {
            if ancestor.is(ClosureExprSyntax.self) { return false }
            if ancestor.id == root.id { return true }
            node = ancestor.parent
        }
        return false
    }
}
