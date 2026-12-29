import SwiftSyntax

/// Names that `PurityInferrer` takes for a marker only in the form that has the effect, because
/// packages use the same names for something harmless: a function `dump`, a property `arguments`, a
/// `ProcessInfo.ThermalState` handed in. `debugPrint` is here only because it can write to a string.
///
/// A name that no pure function has a use for is in `PurityInferrer`'s own lists instead, and counts
/// wherever it is written (#70). Which list each name belongs in was measured, over the functions
/// judged pure in 125 local projects.
///
/// **What it takes for the library's and may not be:**
/// - a type's own function, when it is inherited, inside an `#if` or declared in another file;
/// - a function at the top of a file, because Swift chooses between it and the library's by the types
///   of the arguments, and a wrapper of that name calls the library's;
/// - a type's own `shuffle()` called on anything but `self`, and a case of the package's own called `.processInfo`;
/// - the package's own type that has a library type's name.
///
/// **Not seen:**
/// - a free function other than `debugPrint` passed as a value, as in `paths.forEach(unlink)`, because a
///   bare `sleep` or `time` is most often a property;
/// - a value that was passed in or is in a property, as in `info.hostName` on a `ProcessInfo`, or
///   `logger.info("…")`, or a stream that an `inout` parameter hands in;
/// - a new logger that is kept first, unless `let log = Logger(…)` declares it in the same body;
/// - `time` given a pointer in a variable;
/// - `.main` without `Bundle` in front, except as a whole argument, `bundle: .main`, or as a default
///   value for a bundle;
/// - a library type's member by its name alone or behind `Self`, in an extension of that type.
enum MarkerUses {

    /// Members that read the process, or put it to sleep, with the type they are the library's on.
    private static let members: [String: String] = [
        "processInfo": "ProcessInfo",
        "main": "Bundle",
        "arguments": "CommandLine", "argc": "CommandLine", "unsafeArgv": "CommandLine",
        "sleep": "Thread",
    ]

    /// The types in `members`, by the modules `LibraryName` accepts them behind.
    static let foundationTypes: Set<String> = ["ProcessInfo", "Bundle", "Thread"]
    static let standardTypes: Set<String> = ["CommandLine"]

    /// The free functions, by their modules in the same way.
    static let standardFunctions: Set<String> = ["dump", "readLine"]
    static let cFunctions: Set<String> = ["puts", "unlink", "sleep", "time", "rand"]
    private static let functions = standardFunctions.union(cFunctions)

    static let loggerTypes: Set<String> = ["Logger"]

    /// The free functions whose answer the inputs don't decide. The others are side effects.
    private static let nondeterministicFunctions: Set<String> = ["time", "rand"]

    private static let dumpLabels: Set<String> = ["to", "name", "indent", "maxDepth", "maxItems"]

    /// Every name looked for, in one set: every token of every body is asked, and almost none has one.
    private static let names = functions.union(members.keys).union(loggerTypes).union(["debugPrint", "shuffle"])

    /// The refutation for the use `token` names, or `nil`.
    static func refutation(at token: TokenSyntax) -> PurityRefutation? {
        let name = token.unquotedName
        guard names.contains(name),
              let reference = token.parent?.as(DeclReferenceExprSyntax.self) else { return nil }
        if name == "debugPrint" { return isDebugPrint(reference) ? .sideEffectMarker(name) : nil }
        if functions.contains(name), callsLibraryFunction(reference, named: name) {
            return nondeterministicFunctions.contains(name)
                ? .nondeterministicMarker(name + "()") : .sideEffectMarker(name)
        }
        if let type = members[name], let member = member(namedBy: reference) {
            return refutation(for: name, of: type, readBy: member, at: token)
        }
        if name == "shuffle", shufflesInPlace(reference) { return .nondeterministicMarker("shuffle()") }
        return loggerTypes.contains(name) && writesToNewLogger(reference) ? .sideEffectMarker(name) : nil
    }

    private static func refutation(
        for name: String, of type: String, readBy member: MemberAccessExprSyntax, at token: TokenSyntax
    ) -> PurityRefutation? {
        guard let base = member.base else {
            // A contextual type supplies the base: `let info: ProcessInfo = .processInfo`. The other
            // names are common ones, and `.main` is read only in `NSLocalizedString("x", bundle: .main)`.
            if name == "main", member.parent?.as(LabeledExprSyntax.self)?.label?.unquotedName == "bundle" {
                return .nondeterministicMarker("Bundle.main")
            }
            let isRead = name == "processInfo" && !PurityInferrer.isCasePattern(token)
            return isRead ? .nondeterministicMarker("." + name) : nil
        }
        guard LibraryName.named(by: base) == type else { return nil }
        let marker = "\(type).\(name)"
        return name == "sleep" ? .sideEffectMarker(marker) : .nondeterministicMarker(marker)
    }

    // MARK: - Free functions

    /// Whether `reference` is called as the library's function `name`: by its name or behind its
    /// module, with the arguments that function takes.
    private static func callsLibraryFunction(_ reference: DeclReferenceExprSyntax, named name: String) -> Bool {
        guard let call = call(of: reference), LibraryName.named(by: call.calledExpression) == name,
              call.trailingClosure == nil, takes(call.arguments, function: name) else { return false }
        return (member(namedBy: reference) != nil || !isOwnFunction(reference, in: call)) && !writesToString(call)
    }

    /// Whether `reference` prints. No package uses the name for something harmless, so it counts
    /// however it is written, except in a call that writes to a string instead.
    private static func isDebugPrint(_ reference: DeclReferenceExprSyntax) -> Bool {
        PurityInferrer.isMarkerPosition(reference.baseName) && call(of: reference).map(writesToString) != true
    }

    /// Whether `call` writes to a string the code around it declares, as in
    /// `debugPrint(item, to: &result)`, which is how descriptions are built up, or to an `inout`
    /// parameter, whose stream is the caller's choice. Most functions that name `dump` or `debugPrint`
    /// do that. Any other stream can be one that prints: `var output = StandardError()`.
    private static func writesToString(_ call: FunctionCallExprSyntax) -> Bool {
        guard let stream = call.arguments.first(where: { $0.label?.unquotedName == "to" })?.expression,
              let name = stream.as(InOutExprSyntax.self)?.expression.as(DeclReferenceExprSyntax.self),
              name.baseName.text.hasPrefix("$")
                || LocalNameScope.declares(name.baseName.bareName, visibleAt: name.baseName),
              let local = ReceiverTypeFinder().declaration(of: name) else { return false }
        return local.isShared || local.type == WrittenType(name: "String")
    }

    /// Whether the library's `name` can be called with `arguments`.
    private static func takes(_ arguments: LabeledExprListSyntax, function name: String) -> Bool {
        let labels = arguments.map { $0.label?.unquotedName }
        switch name {
        case "rand":
            return labels.isEmpty

        case "readLine":
            return labels.isEmpty || labels == ["strippingNewline"]

        case "dump":
            return !labels.isEmpty && labels[0] == nil
                && labels.dropFirst().allSatisfy { $0.map(dumpLabels.contains) == true }

        case "time":
            // It takes a pointer, written `nil` or `&now`. `time(hours)` is most likely the package's own.
            guard labels == [nil], let argument = arguments.first?.expression else { return false }
            return argument.is(NilLiteralExprSyntax.self) || argument.is(InOutExprSyntax.self)

        default:
            return labels == [nil]
        }
    }

    /// Whether Swift takes `reference`, called without a base, for something the code around it
    /// declares: a local, or a member of a type around it.
    private static func isOwnFunction(_ reference: DeclReferenceExprSyntax, in call: FunctionCallExprSyntax) -> Bool {
        LocalNameScope.declares(reference.baseName.unquotedName, visibleAt: reference.baseName)
            || isMember(reference, in: call)
    }

    /// Whether a type around `reference` has a member that `call` can be a call of, in any of the
    /// type's declarations in this file.
    private static func isMember(_ reference: DeclReferenceExprSyntax, in call: FunctionCallExprSyntax) -> Bool {
        var current = reference.parent
        while let node = current {
            if let type = DeclaredType(node),
               declarations(of: type).flatMap(\.members).contains(where: { declares(call, Syntax($0.decl)) }) {
                return true
            }
            current = node.parent
        }
        return false
    }

    /// `type` and the file's other declarations of it, without the extensions that are only for some
    /// of its values, `where Element == Card`. A type in a function has no extensions.
    private static func declarations(of type: DeclaredType) -> [DeclaredType] {
        guard let path = DeclaredType.path(of: type.node) else { return [type] }
        return DeclaredType.all(called: type.name, inFileOf: type.node)
            .filter { DeclaredType.path(of: $0.node) == path }
            .filter { $0.node.id == type.node.id || $0.node.as(ExtensionDeclSyntax.self)?.genericWhereClause == nil }
    }

    /// Whether `declaration` is what `call` names. A function counts only if it takes the arguments: an
    /// array's `shuffle(seed:)` leaves `shuffle()` the library's.
    private static func declares(_ call: FunctionCallExprSyntax, _ declaration: Syntax) -> Bool {
        guard let shape = CallSiteShape.from(call: call) else { return false }
        if let function = declaration.as(FunctionDeclSyntax.self) {
            return DeclarationShape.from(declaration: function).accepts(shape)
        }
        if let cases = declaration.as(EnumCaseDeclSyntax.self) {
            return cases.elements.contains { $0.name.unquotedName == shape.signature.name }
        }
        return declaration.as(VariableDeclSyntax.self)?.bindings.contains {
            LocalNameScope.patternNames(Syntax($0.pattern)).contains(shape.signature.name)
        } == true
    }

    // MARK: - Methods

    /// Whether `reference` is the `shuffle` of `deck.shuffle()`, or of `shuffle()` in a collection's
    /// extension. With `using:` it draws from the generator it was given.
    private static func shufflesInPlace(_ reference: DeclReferenceExprSyntax) -> Bool {
        guard let call = call(of: reference), call.arguments.isEmpty, call.trailingClosure == nil else { return false }
        guard let member = member(namedBy: reference) else { return !isOwnFunction(reference, in: call) }
        guard let base = member.base else { return false }
        let isOnSelf = base.as(DeclReferenceExprSyntax.self)?.baseName.tokenKind == .keyword(.self)
        return !isOnSelf || !isMember(reference, in: call)
    }

    /// Whether `reference` is the `Logger` of `Logger(…).info("…")`, or of a `let log = Logger(…)`
    /// that is written to in the same body. One that is only made writes nothing.
    private static func writesToNewLogger(_ reference: DeclReferenceExprSyntax) -> Bool {
        guard let making = PurityInferrer.construction(namedBy: reference) else { return false }
        if isLogged(to: Syntax(making)) { return true }
        guard let binding = making.parent?.parent?.as(PatternBindingSyntax.self),
              let name = binding.pattern.as(IdentifierPatternSyntax.self)?.identifier.unquotedName,
              let statements = binding.parent?.parent?.parent?.parent?.as(CodeBlockItemListSyntax.self)
        else { return false }
        return statements.tokens(viewMode: .sourceAccurate).contains { token in
            token.unquotedName == name && token.parent.map(isLogged) == true
        }
    }

    /// Whether `logger` is the base of a call that writes to it, `logger.info("…")`.
    private static func isLogged(to logger: Syntax) -> Bool {
        guard let method = logger.parent?.as(MemberAccessExprSyntax.self), method.base?.id == logger.id,
              CallSiteEffectInferrer.loggerLevelMethods.contains(method.declName.baseName.unquotedName) else {
            return false
        }
        return call(of: Syntax(method)) != nil
    }

    // MARK: - Shapes

    /// The member access `reference` is the name of, `nil` for a name by itself or a base.
    private static func member(namedBy reference: DeclReferenceExprSyntax) -> MemberAccessExprSyntax? {
        guard let member = reference.parent?.as(MemberAccessExprSyntax.self),
              member.declName.id == reference.id else { return nil }
        return member
    }

    /// The call of `reference`, written with a base or without.
    private static func call(of reference: DeclReferenceExprSyntax) -> FunctionCallExprSyntax? {
        call(of: member(namedBy: reference).map(Syntax.init) ?? Syntax(reference))
    }

    /// The call whose callee is `callee`.
    private static func call(of callee: Syntax) -> FunctionCallExprSyntax? {
        guard let call = callee.parent?.as(FunctionCallExprSyntax.self),
              call.calledExpression.id == callee.id else { return nil }
        return call
    }
}
