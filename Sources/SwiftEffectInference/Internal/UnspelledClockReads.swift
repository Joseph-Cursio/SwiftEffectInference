import SwiftSyntax

/// Clock reads that `NondeterminismSources` doesn't know. Most don't spell the type they read, as in
/// `date < .now`, or are about now by their name, as in `date.timeIntervalSinceNow` and
/// `calendar.isDateInToday(date)`. The rest are rarer types and members, such as `DateInterval()`
/// and `Date.timeIntervalSinceReferenceDate`.
///
/// `PurityInferrer` matches the same names in its token scan, where refuting too much is free.
/// `ClockDeterminismRefuter` can't share that scan, since a false witness contradicts an honest
/// claim. So this reads the shape around the name: a parameter called `timeIntervalSinceNow` is no
/// read, and nor is `case .now:`, which matches an enum's case.
///
/// **Kept out of `NondeterminismSources`,** whose sources SwiftProjectLint's rules report as well. An
/// entry there would widen those rules, and their scope is declared rather than inherited.
///
/// **What it takes for a read and may not be:** a package type's own static `now`, or an enum's case
/// `now` used as a value, as in `run(at: .now)` and `let start: Start = .now`; a package type's own
/// member that has one of the names, such as `event.timeIntervalSinceNow`; and its own initializer,
/// as in `let job: Job = .init(timeIntervalSinceNow: 60)`.
enum UnspelledClockReads {

    /// A read's name, for a diagnostic, and where it is.
    struct Read {
        let marker: String
        let position: AbsolutePosition
    }

    /// `Calendar`'s questions about today, which compare with now even when the calendar was handed in.
    private static let dayMembers: Set<String> = ["isDateInToday", "isDateInYesterday", "isDateInTomorrow"]

    /// The read `reference` names, or `nil`. Every name in a body is asked, so the name is compared
    /// before anything around it is looked at.
    static func read(at reference: DeclReferenceExprSyntax) -> Read? {
        let token = reference.baseName
        guard let marker = marker(for: token, named: token.unquotedName), !isWritten(token) else { return nil }
        // `.now`, `NSDate.now` and `Date.…` start at the member access, which has at most a type's name
        // in front. Any other name can end a chain of many lines, and it is the name that reads.
        let isMember = marker == ".now" || marker == "NSDate.now" || marker.hasPrefix("Date.")
        let start = isMember ? reference.parent ?? Syntax(reference) : Syntax(reference)
        return Read(marker: marker, position: start.positionAfterSkippingLeadingTrivia)
    }

    private static func marker(for token: TokenSyntax, named name: String) -> String? {
        switch name {
        case "now":
            if isBaseLessNow(token) { return ".now" }
            return PurityInferrer.isBridgedNow(token) ? "NSDate.now" : nil

        case "timeIntervalSinceNow":
            return isTimeSinceNow(token) ? name : nil

        case _ where dayMembers.contains(name):
            return asksAboutToday(token) ? name : nil

        case "timeIntervalSinceReferenceDate":
            // The type's own is the time now. A date's is that date.
            return memberWithBase(token)?.base.flatMap(LibraryName.named) == "Date" ? "Date.\(name)" : nil

        case "DateInterval", "NSDate":
            return PurityInferrer.isFreshConstruction(token) ? "\(name)()" : nil

        case "nextDaylightSavingTimeTransition":
            // With `(after:)` it names the method, which takes its instant. Without it, the method passed
            // as a value, as in `dates.map(zone.nextDaylightSavingTimeTransition)`, looks like the property.
            let namesMethod = token.parent?.as(DeclReferenceExprSyntax.self)?.argumentNames != nil
            return !namesMethod && PurityInferrer.readsNowByDefault(token) ? name : nil

        case "secondsFromGMT", "isDaylightSavingTime", "daylightSavingTimeOffset":
            // Methods of `TimeZone`, so one that isn't called takes its instant later. `NSTimeZone` has
            // them as properties that read now. Those are missed, as a package's own look the same.
            return call(of: token) != nil && PurityInferrer.readsNowByDefault(token) ? name : nil

        case "formatted":
            return isRelativeFormatting(token) ? "formatted(.relative)" : nil

        default:
            return nil
        }
    }

    /// The read `call` makes with its label: `NSDate(timeIntervalSinceNow: 60)`, `.init(…)` for a date
    /// whose type isn't written, or `Self(…)` in an extension of a date. `NondeterminismSources` knows
    /// `Date(timeIntervalSinceNow:)`.
    static func read(of call: FunctionCallExprSyntax) -> Read? {
        guard call.arguments.count == 1,
              call.arguments.first?.label?.unquotedName == "timeIntervalSinceNow" else { return nil }
        let type: String
        switch LibraryName.called(by: call.calledExpression) {
        case "NSDate":
            type = "NSDate"

        case "Self", "self":
            guard let extended = enclosingExtension(of: Syntax(call)),
                  extended == "Date" || extended == "NSDate" else { return nil }
            type = "Self"

        default:
            guard let member = call.calledExpression.as(MemberAccessExprSyntax.self), member.base == nil,
                  member.declName.baseName.tokenKind == .keyword(.`init`) else { return nil }
            type = ".init"
        }
        return Read(marker: "\(type)(timeIntervalSinceNow:)", position: call.positionAfterSkippingLeadingTrivia)
    }

    // MARK: - Shapes

    /// Whether `token` is a date's `timeIntervalSinceNow`, which is a property. Called, or behind nothing
    /// but a dot, it is something else's.
    private static func isTimeSinceNow(_ token: TokenSyntax) -> Bool {
        call(of: token) == nil && (isPropertyRead(token) || isOwnMember(token, of: ["Date", "NSDate"]))
    }

    /// Whether `token` is a calendar's member from `dayMembers`, called or not. Given more than the date,
    /// it is a package's own, and may be given its instant.
    private static func asksAboutToday(_ token: TokenSyntax) -> Bool {
        if let call = call(of: token), !takesOneUnlabeledArgument(call) { return false }
        return memberWithBase(token) != nil || isOwnMember(token, of: ["Calendar", "NSCalendar"])
    }

    /// Whether `token` is the `now` of `.now` or `.now()`, and not an enum's case: one in a pattern, one
    /// that carries a value, as in `.now(delay)`, or one something is compared with, as in
    /// `strategy == .now`. No one tests a date for being exactly now.
    private static func isBaseLessNow(_ token: TokenSyntax) -> Bool {
        guard PurityInferrer.isBaseLessMember(token), let member = token.parent?.parent else { return false }
        if let call = call(of: token), !call.arguments.isEmpty || call.trailingClosure != nil { return false }
        return !isMatchedByPattern(member) && !isTestedForEquality(member)
    }

    /// Whether a pattern matches `node` itself, alone or in a tuple, an optional or another case:
    /// `case .now:`, `case (.now, 0):`, `case .now?:`. In a range, `case ..<(.now):`, or given to a
    /// function called by its name alone, `case before(.now):`, it is a value.
    private static func isMatchedByPattern(_ node: Syntax) -> Bool {
        var current = node.parent
        while let ancestor = current {
            switch ancestor.as(SyntaxEnum.self) {
            case .expressionPattern:
                return true

            case .functionCallExpr(let call) where call.calledExpression.is(DeclReferenceExprSyntax.self):
                return false

            case .labeledExpr, .labeledExprList, .tupleExpr, .optionalChainingExpr, .functionCallExpr:
                current = ancestor.parent

            default:
                return false
            }
        }
        return false
    }

    /// Whether `node` is a whole side of `==` or `!=`. In `deadline == .now + 1` it is only part of one,
    /// as it is beside any operator that binds tighter.
    private static func isTestedForEquality(_ node: Syntax) -> Bool {
        let (before, after) = operators(beside: node)
        let names = [before, after].compactMap { $0?.as(BinaryOperatorExprSyntax.self)?.operator.text }
        return names.contains { $0 == "==" || $0 == "!=" }
            && names.allSatisfy { ["==", "!=", "&&", "||"].contains($0) }
    }

    /// Whether `token` names what is written to: `day.isDateInToday = true`, or `+=` or `&` with it. No
    /// library member with one of the names can be set, so it is a package's own.
    private static func isWritten(_ token: TokenSyntax) -> Bool {
        guard let expression = memberWithBase(token).map(Syntax.init) ?? token.parent else { return false }
        return operators(beside: expression).after.map(CaptureMutationChecker.isAssignment) == true
            || expression.parent?.is(InOutExprSyntax.self) == true
    }

    /// The operators next to `node`. A folded tree has only the one that `node` is an operand of.
    private static func operators(beside node: Syntax) -> (before: ExprSyntax?, after: ExprSyntax?) {
        if let infix = node.parent?.as(InfixOperatorExprSyntax.self) {
            return infix.leftOperand.id == node.id ? (nil, infix.operator) : (infix.operator, nil)
        }
        guard let elements = node.parent?.as(ExprListSyntax.self),
              let index = elements.index(where: { $0.id == node.id }) else { return (nil, nil) }
        let next = elements.index(after: index)
        return (
            index == elements.startIndex ? nil : elements[elements.index(before: index)],
            next == elements.endIndex ? nil : elements[next]
        )
    }

    /// The member access `token` is the name of, when it has a base.
    private static func memberWithBase(_ token: TokenSyntax) -> MemberAccessExprSyntax? {
        guard let reference = token.parent?.as(DeclReferenceExprSyntax.self),
              let member = reference.parent?.as(MemberAccessExprSyntax.self),
              member.declName.id == reference.id, member.base != nil else { return nil }
        return member
    }

    /// The call whose callee `token` ends: `calendar.isDateInToday(date)`, `isDateInToday(date)`.
    private static func call(of token: TokenSyntax) -> FunctionCallExprSyntax? {
        guard let reference = token.parent?.as(DeclReferenceExprSyntax.self) else { return nil }
        var callee = Syntax(reference)
        if let member = reference.parent?.as(MemberAccessExprSyntax.self), member.declName.id == reference.id {
            callee = Syntax(member)
        }
        guard let call = callee.parent?.as(FunctionCallExprSyntax.self),
              call.calledExpression.id == callee.id else { return nil }
        return call
    }

    private static func takesOneUnlabeledArgument(_ call: FunctionCallExprSyntax) -> Bool {
        call.arguments.count == 1 && call.arguments.first?.label == nil && call.trailingClosure == nil
    }

    /// Whether `token` is a member read from a base or through a key path.
    private static func isPropertyRead(_ token: TokenSyntax) -> Bool {
        token.parent?.parent?.is(KeyPathPropertyComponentSyntax.self) == true || memberWithBase(token) != nil
    }

    /// Whether `token` is a member of one of `types` read without `self` in an extension of that type:
    /// `extension Date { var isPast: Bool { timeIntervalSinceNow < 0 } }`.
    private static func isOwnMember(_ token: TokenSyntax, of types: Set<String>) -> Bool {
        guard let reference = token.parent?.as(DeclReferenceExprSyntax.self),
              // The name after a dot is another value's member. The one before it can be this one's.
              reference.parent?.as(MemberAccessExprSyntax.self)?.declName.id != reference.id,
              reference.parent?.is(KeyPathPropertyComponentSyntax.self) != true,
              let extended = enclosingExtension(of: Syntax(reference)),
              types.contains(extended) else { return false }
        return !LocalNameScope.declares(token.unquotedName, visibleAt: token)
    }

    /// The name of the type the nearest type declaration around `node` extends, without its module,
    /// or `nil` when that declaration isn't an extension.
    private static func enclosingExtension(of node: Syntax) -> String? {
        var current = node.parent
        while let ancestor = current {
            switch ancestor.as(SyntaxEnum.self) {
            case .extensionDecl(let declaration):
                let type = declaration.extendedType
                if let name = type.as(IdentifierTypeSyntax.self)?.name.unquotedName { return name }
                guard let member = type.as(MemberTypeSyntax.self),
                      member.baseType.as(IdentifierTypeSyntax.self)?.name.unquotedName == "Foundation" else {
                    return nil
                }
                return member.name.unquotedName

            case .structDecl, .classDecl, .enumDecl, .actorDecl, .protocolDecl:
                return nil

            default:
                current = ancestor.parent
            }
        }
        return nil
    }

    /// Whether `token` is the `formatted` of `date.formatted(.relative(presentation: .named))`, which
    /// writes how long ago the date is. The style can have modifiers, `.relative(…).locale(…)`, or be
    /// spelled `Date.RelativeFormatStyle(…)`. One held in a variable isn't seen. The other styles read
    /// the user's settings at most.
    private static func isRelativeFormatting(_ token: TokenSyntax) -> Bool {
        guard memberWithBase(token) != nil, let call = call(of: token), takesOneUnlabeledArgument(call) else {
            return false
        }
        var style = call.arguments.first?.expression
        while let current = style {
            if let made = current.as(FunctionCallExprSyntax.self) {
                if isRelativeStyle(made) { return true }
                style = made.calledExpression
            } else {
                style = current.as(MemberAccessExprSyntax.self)?.base
            }
        }
        return false
    }

    /// Whether `call` makes a relative style, and not a package's own that is given what to relate to.
    private static func isRelativeStyle(_ call: FunctionCallExprSyntax) -> Bool {
        var made = call.calledExpression.as(MemberAccessExprSyntax.self)
        if made?.declName.baseName.tokenKind == .keyword(.`init`) {
            made = made?.base?.as(MemberAccessExprSyntax.self)
        }
        guard let member = made else { return false }
        switch member.declName.baseName.unquotedName {
        case "relative":
            return member.base == nil && call.arguments.first?.label?.unquotedName == "presentation"

        case "RelativeFormatStyle":
            return member.base.flatMap(LibraryName.named) == "Date"

        default:
            return false
        }
    }
}
