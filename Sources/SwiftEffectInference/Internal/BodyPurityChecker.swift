import SwiftSyntax

/// Looks for anything in a function that keeps it from being pure although the calls
/// `BodyEffectInferrer` counts are.
///
/// Whatever it can't account for counts against the function, as `.pure` is a claim
/// about all of it:
/// - a call that isn't known to be pure, wherever it is: in a default argument, a nested
///   function or a `Task`, or a call of the function's own parameter or variable;
/// - an operator that isn't the standard library's, and a macro;
/// - a write to anything but a variable of its own: see `OwnVariables`. A parameter isn't
///   one: only an `inout` one can be assigned to, and a write through any other goes to an
///   object.
///
/// It goes through nothing `PurityInferrer` already covers: markers, traps, `throws` and
/// `async`.
final class BodyPurityChecker: SourceAccurateSyntaxVisitor {
    private let parameters: Set<String>
    private let ownVariables: OwnVariables
    private let isPureCall: (FunctionCallExprSyntax) -> Bool
    private var isPure = true

    /// Whether nothing in `function` is against its being pure.
    static func isPure(
        _ function: FunctionDeclSyntax,
        resolve: (FunctionCallExprSyntax) -> BodyInference?
    ) -> Bool {
        guard let body = function.body else { return false }
        let names = function.parameterList.map { ($0.secondName ?? $0.firstName).unquotedName }
        return isPure(function, body: body.statements, parameters: names, resolve: resolve)
    }

    /// The same for `closure`.
    static func isPure(
        _ closure: ClosureExprSyntax,
        resolve: (FunctionCallExprSyntax) -> BodyInference?
    ) -> Bool {
        let names: [String] = switch closure.signature?.parameterClause {
        case .simpleInput(let list): list.map(\.name.unquotedName)
        case .parameterClause(let clause): clause.parameters.map { ($0.secondName ?? $0.firstName).unquotedName }
        case nil: []
        }
        return isPure(closure, body: closure.statements, parameters: names, resolve: resolve)
    }

    private static func isPure(
        _ whole: some SyntaxProtocol,
        body: CodeBlockItemListSyntax,
        parameters: [String],
        resolve: (FunctionCallExprSyntax) -> BodyInference?
    ) -> Bool {
        withoutActuallyEscaping(resolve) { resolve in
            let checker = BodyPurityChecker(parameters: Set(parameters), ownVariables: OwnVariables(in: body)) {
                resolve($0)?.effect == .pure
            }
            checker.walk(whole)
            return checker.isPure
        }
    }

    private init(
        parameters: Set<String>,
        ownVariables: OwnVariables,
        isPureCall: @escaping (FunctionCallExprSyntax) -> Bool
    ) {
        self.parameters = parameters
        self.ownVariables = ownVariables
        self.isPureCall = isPureCall
        super.init()
    }

    // MARK: Calls

    override func visit(_ node: FunctionCallExprSyntax) -> SyntaxVisitorContinueKind {
        if !isEnumCasePattern(node), isCallOfOwnValue(node) || !isPureCall(node) { isPure = false }
        return .visitChildren
    }

    /// Whether what is called is a parameter or a variable, and not the function with its name that
    /// the resolver finds. A function in a variable is called without labels.
    private func isCallOfOwnValue(_ call: FunctionCallExprSyntax) -> Bool {
        guard let name = call.calledExpression.as(DeclReferenceExprSyntax.self)?.baseName.unquotedName,
              call.arguments.allSatisfy({ $0.label == nil }) else { return false }
        return parameters.contains(name) || ownVariables.mayContain(name, at: call)
    }

    /// `case .circle(let radius)` and `case let Shape.circle(radius)`, which the parser gives as calls.
    private func isEnumCasePattern(_ call: FunctionCallExprSyntax) -> Bool {
        guard let member = call.calledExpression.as(MemberAccessExprSyntax.self),
              member.base == nil || call.arguments.contains(where: { $0.expression.is(PatternExprSyntax.self) })
        else { return false }
        var node = Syntax(call)
        while let parent = node.parent {
            if parent.is(ExpressionPatternSyntax.self) { return true }
            // Inside another case's values, or their labels.
            guard parent.is(LabeledExprSyntax.self) || parent.is(LabeledExprListSyntax.self)
                || parent.is(TupleExprSyntax.self) || parent.is(OptionalChainingExprSyntax.self)
                || parent.as(FunctionCallExprSyntax.self).map(isEnumCasePattern) == true else { return false }
            node = parent
        }
        return false
    }

    override func visit(_ node: MacroExpansionExprSyntax) -> SyntaxVisitorContinueKind {
        if !Self.sourceLocations.contains(node.macroName.text) { isPure = false }
        return .visitChildren
    }

    override func visit(_: MacroExpansionDeclSyntax) -> SyntaxVisitorContinueKind {
        isPure = false
        return .skipChildren
    }

    // MARK: Operators

    override func visit(_ node: BinaryOperatorExprSyntax) -> SyntaxVisitorContinueKind {
        refuteUnlessStandard(node.operator)
        return .visitChildren
    }

    override func visit(_ node: PrefixOperatorExprSyntax) -> SyntaxVisitorContinueKind {
        refuteUnlessStandard(node.operator)
        return .visitChildren
    }

    override func visit(_ node: PostfixOperatorExprSyntax) -> SyntaxVisitorContinueKind {
        refuteUnlessStandard(node.operator)
        return .visitChildren
    }

    private func refuteUnlessStandard(_ token: TokenSyntax) {
        if !Self.standardOperators.contains(token.text), !Self.assigningOperators.contains(token.text) {
            isPure = false
        }
    }

    // MARK: Writes

    /// `a = b` as the parser gives it: a flat list of operands and operators.
    override func visit(_ node: SequenceExprSyntax) -> SyntaxVisitorContinueKind {
        let elements = Array(node.elements)
        for (target, element) in zip(elements, elements.dropFirst()) where isAssignment(element) {
            checkWrite(to: target)
        }
        return .visitChildren
    }

    /// The same, in a tree that has been through an `OperatorTable`.
    override func visit(_ node: InfixOperatorExprSyntax) -> SyntaxVisitorContinueKind {
        if isAssignment(node.operator) { checkWrite(to: node.leftOperand) }
        return .visitChildren
    }

    override func visit(_ node: InOutExprSyntax) -> SyntaxVisitorContinueKind {
        checkWrite(to: node.expression)
        return .visitChildren
    }

    private func isAssignment(_ element: ExprSyntax) -> Bool {
        if element.is(AssignmentExprSyntax.self) { return true }
        guard let binary = element.as(BinaryOperatorExprSyntax.self) else { return false }
        return Self.assigningOperators.contains(binary.operator.text)
    }

    private func checkWrite(to target: ExprSyntax) {
        if target.is(DiscardAssignmentExprSyntax.self) { return }
        if let tuple = target.as(TupleExprSyntax.self) {
            for element in tuple.elements { checkWrite(to: element.expression) }
            return
        }
        if let name = target.as(DeclReferenceExprSyntax.self)?.baseName.unquotedName {
            if !ownVariables.canAssign(name, at: target) { isPure = false }
            return
        }
        if rootName(of: target).map({ ownVariables.canWriteThrough($0, at: target) }) != true { isPure = false }
    }

    /// The name of the variable that holds what `target` is a part of, if it is one.
    private func rootName(of target: ExprSyntax) -> String? {
        if let reference = target.as(DeclReferenceExprSyntax.self) { return reference.baseName.unquotedName }
        if let member = target.as(MemberAccessExprSyntax.self) { return member.base.flatMap(rootName) }
        if let element = target.as(SubscriptCallExprSyntax.self) { return rootName(of: element.calledExpression) }
        if let chain = target.as(OptionalChainingExprSyntax.self) { return rootName(of: chain.expression) }
        if let unwrap = target.as(ForceUnwrapExprSyntax.self) { return rootName(of: unwrap.expression) }
        return nil
    }

    // MARK: Vocabulary

    /// Macros that give a place in the source.
    private static let sourceLocations: Set<String> = [
        "file", "fileID", "filePath", "line", "column", "function",
    ]

    private static let standardOperators: Set<String> = [
        "+", "-", "*", "/", "%", "&+", "&-", "&*",
        "&", "|", "^", "~", "<<", ">>", "&<<", "&>>",
        "==", "!=", "<", ">", "<=", ">=", "===", "!==", "~=",
        "&&", "||", "!", "??", "...", "..<",
    ]

    private static let assigningOperators: Set<String> = [
        "+=", "-=", "*=", "/=", "%=", "&+=", "&-=", "&*=",
        "&=", "|=", "^=", "<<=", ">>=", "&<<=", "&>>=",
    ]
}
