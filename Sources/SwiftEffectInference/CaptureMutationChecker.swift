import SwiftSyntax

/// Every name a body binds — `let`/`var`, `if let`, `for … in`, `case let`, and the parameters of
/// any closure or function nested inside it.
///
/// Nested closures' parameters belong here for the same reason their `let`s and `var`s do: they are
/// names the region binds for itself, not state reaching in from outside it. Collecting the pattern
/// bindings while omitting the parameters gave one region two different definitions of "local", so
/// `xs.reduce(into: 0) { acc, x in acc += x }` nested inside a closure read as a captured write when
/// `acc` is as local as any `var`.
///
/// **The set is flat: scopes are not tracked.** A name bound by one nested closure counts as local
/// everywhere in the outer body, so a genuine captured write to `total` goes unrecorded if some
/// unrelated nested closure also binds a `total`. That approximation is not new — it was already
/// true of nested `let`/`var` — and it errs toward calling a closure pure, which is the direction a
/// caller can check cheaply.
///
/// **`if let cache` binds nothing new.** It gives a name back to the value that already had it, and
/// a `let` can only be written through when that value is an object. So the write lands wherever
/// `cache` came from: the capture, unless the body binds `cache` somewhere else. `if var cache` is
/// a copy, and a local.
private final class BoundNameCollector: SourceAccurateSyntaxVisitor {
    var names: Set<String> = []

    override func visit(_ node: IdentifierPatternSyntax) -> SyntaxVisitorContinueKind {
        names.insert(node.identifier.unquotedName)
        return .visitChildren
    }

    /// `if let cache`, with nothing after the name.
    override func visit(_ node: OptionalBindingConditionSyntax) -> SyntaxVisitorContinueKind {
        let isOwnName = node.initializer == nil && node.bindingSpecifier.tokenKind == .keyword(.let)
        return isOwnName ? .skipChildren : .visitChildren
    }

    /// `rows.forEach { row in … }` — the shorthand parameter list.
    override func visit(_ node: ClosureShorthandParameterSyntax) -> SyntaxVisitorContinueKind {
        names.insert(node.name.unquotedName)
        return .visitChildren
    }

    /// `rows.forEach { (row: Row) in … }` — the full parameter clause. The *second* name is the one
    /// the body refers to when both are written.
    override func visit(_ node: ClosureParameterSyntax) -> SyntaxVisitorContinueKind {
        names.insert((node.secondName ?? node.firstName).unquotedName)
        return .visitChildren
    }

    /// `func add(_ row: Row, to rows: inout [Row])`, declared in the body.
    override func visit(_ node: FunctionParameterSyntax) -> SyntaxVisitorContinueKind {
        names.insert((node.secondName ?? node.firstName).unquotedName)
        return .visitChildren
    }
}

/// Detects a closure writing to something it captured rather than declared.
///
/// A capture that is only *read* becomes a parameter when the closure is lifted into a named
/// function, and the lifted function is pure. A capture that is *written* cannot be lifted into
/// anything pure — the closure's whole job is the side effect, and no signature change fixes that.
///
/// A write is one of three things (#40):
/// - an assignment, plain or compound, to the name or to anything reached through it: `total += 1`,
///   `self?.x = 1`, `(a, b) = (1, 2)`;
/// - passing it `inout`: `swap(&a, &b)`;
/// - calling one of the standard library's mutating methods on it: `results.append(x)`.
///
/// **Not seen:** a mutating method of any other name, a method called on an object that then changes
/// itself, and a write through a local that refers to a captured object (`let model = self.model;
/// model.x = 1`). Each needs the callee's declaration or a type, which syntax doesn't have.
///
/// Names bound by the closure itself — its parameters, and any `let`/`var` in its body — are fair
/// game to assign to: they are locals, not state. So are the parameters of any closure nested inside
/// it, `$0` included; see `BoundNameCollector`. `self` never is: `guard let self` unwraps the
/// captured one.
final class CaptureMutationChecker: SourceAccurateSyntaxVisitor {

    private let locallyBound: Set<String>

    /// The first captured name written to, or `nil` when none is.
    private(set) var mutatedName: String?

    init(closure: ClosureExprSyntax, viewMode _: SyntaxTreeViewMode) {
        self.locallyBound = Self.namesBound(by: closure)
        super.init()
    }

    /// The folded form — present when the tree has been through an `OperatorTable`.
    override func visit(_ node: InfixOperatorExprSyntax) -> SyntaxVisitorContinueKind {
        guard Self.isAssignment(node.operator) else { return .visitChildren }
        refuteIfCaptured(node.leftOperand)
        return .visitChildren
    }

    /// The *unfolded* form, which is what `Parser.parse` actually produces: an operator sequence is
    /// a flat `SequenceExprSyntax` until an `OperatorTable` folds it, so a visitor that only knows
    /// `InfixOperatorExprSyntax` sees no assignments at all.
    override func visit(_ node: SequenceExprSyntax) -> SyntaxVisitorContinueKind {
        let elements = Array(node.elements)
        for (index, element) in elements.enumerated()
        where index > 0 && Self.isAssignment(element) {
            refuteIfCaptured(elements[index - 1])
        }
        return .visitChildren
    }

    override func visit(_ node: InOutExprSyntax) -> SyntaxVisitorContinueKind {
        refuteIfCaptured(node.expression)
        return .visitChildren
    }

    override func visit(_ node: FunctionCallExprSyntax) -> SyntaxVisitorContinueKind {
        if let receiver = StdlibMutatingMethods.receiver(of: node) { refuteIfCaptured(receiver) }
        return .visitChildren
    }

    /// Records a mutation when `target` writes through something the closure captured rather than
    /// declared.
    private func refuteIfCaptured(_ target: ExprSyntax) {
        if let tuple = target.as(TupleExprSyntax.self) {
            for element in tuple.elements { refuteIfCaptured(element.expression) }
            return
        }
        guard let root = rootName(of: target) else { return }
        guard root == "self" || !locallyBound.contains(root), !Self.isShorthandParameter(root) else { return }
        if mutatedName == nil { mutatedName = root }
    }

    /// `$0`, `$1`, … — a shorthand parameter is by construction bound by *some* enclosing closure and
    /// can never be a capture from outside every closure. Named parameters are already treated as
    /// locals, so the shorthand spelling of the same thing has to agree.
    ///
    /// The digit check matters: `$` also prefixes a property wrapper's projected value, and
    /// `$isPresented.wrappedValue = true` writes through a genuine capture. Only `$` followed by
    /// digits is a closure parameter.
    static func isShorthandParameter(_ name: String) -> Bool {
        guard name.hasPrefix("$") else { return false }
        let digits = name.dropFirst()
        return !digits.isEmpty && digits.allSatisfy(\.isNumber)
    }

    /// The standard library's operators that end in `=` and only compare, SIMD's among them.
    ///
    /// SIMD's `.&=`, `.|=` and `.^=` do assign, so a leading dot settles nothing. Neither does the name
    /// of a package's own operator, which counts as an assignment when it ends in `=`.
    private static let comparisons: Set<String> = [
        "==", "!=", "<=", ">=", "===", "!==", "~=", ".==", ".!=", ".<=", ".>="
    ]

    /// `=`, and the compound forms (`+=`, `-=`, …) — all of which write to the left-hand side.
    static func isAssignment(_ operatorExpr: ExprSyntax) -> Bool {
        if operatorExpr.is(AssignmentExprSyntax.self) { return true }
        guard let binary = operatorExpr.as(BinaryOperatorExprSyntax.self) else { return false }
        return binary.operator.text.hasSuffix("=")
            && !comparisons.contains(binary.operator.text)
    }

    /// The base identifier a write ultimately goes through: `a` in `a`, `a.b`, `a[0].b`, `a?.b`, `a!.b`
    /// and `(a as? B)?.c`. `self.x = …` yields `self`, which is never locally bound, so it refutes, and
    /// so does `super.x = …`, which writes to the same object.
    private func rootName(of expr: ExprSyntax) -> String? {
        if let reference = expr.as(DeclReferenceExprSyntax.self) { return reference.baseName.unquotedName }
        if expr.is(SuperExprSyntax.self) { return "self" }
        return base(of: expr).flatMap(rootName(of:))
    }

    /// What `expr` reaches its value through, one step in.
    private func base(of expr: ExprSyntax) -> ExprSyntax? {
        switch expr.as(ExprSyntaxEnum.self) {
        case .memberAccessExpr(let member):
            return member.base

        case .subscriptCallExpr(let subscriptExpr):
            return subscriptExpr.calledExpression

        case .optionalChainingExpr(let chain):
            return chain.expression

        case .forceUnwrapExpr(let unwrap):
            return unwrap.expression

        case .tupleExpr(let parentheses):
            return parentheses.elements.count == 1 ? parentheses.elements.first?.expression : nil

        case .asExpr(let cast):
            return cast.expression

        case .sequenceExpr(let sequence):
            // The same cast, unfolded: see `visit(_: SequenceExprSyntax)`.
            let isCast = sequence.elements.dropFirst().first?.is(UnresolvedAsExprSyntax.self) == true
            return isCast ? sequence.elements.first : nil

        default:
            return nil
        }
    }

    /// The closure's own parameters, plus every name it binds in its body.
    private static func namesBound(by closure: ClosureExprSyntax) -> Set<String> {
        var names: Set<String> = []

        if let parameterClause = closure.signature?.parameterClause {
            switch parameterClause {
            case .simpleInput(let list):
                for parameter in list { names.insert(parameter.name.unquotedName) }

            case .parameterClause(let clause):
                for parameter in clause.parameters {
                    names.insert((parameter.secondName ?? parameter.firstName).unquotedName)
                }
            }
        }

        let collector = BoundNameCollector()
        collector.walk(closure.statements)
        return names.union(collector.names)
    }
}
