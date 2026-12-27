import SwiftEffectInference
import SwiftParser
import SwiftSyntax
import Testing

/// Every way a closure can write to what it captured (#40). `ClosurePurityTests` has plain assignment; these are the
/// writes that aren't one, and the calls that look like a write and aren't.
@Suite("Captured writes")
struct CapturedWriteTests {

    private final class FirstClosure: SyntaxVisitor {
        var found: ClosureExprSyntax?

        override func visit(_ node: ClosureExprSyntax) -> SyntaxVisitorContinueKind {
            if found == nil { found = node }
            return .skipChildren
        }
    }

    private func closure(in source: String) throws -> ClosureExprSyntax {
        let finder = FirstClosure(viewMode: .sourceAccurate)
        finder.walk(Parser.parse(source: source))
        return try #require(finder.found)
    }

    /// The captured name all four public answers agree `source`'s first closure writes to.
    private func expectWrite(to name: String, in source: String) throws {
        let closure = try closure(in: source)
        let inferrer = PurityInferrer()
        #expect(inferrer.isPure(closure) == false)
        #expect(inferrer.refutation(for: closure) == .mutatesCapturedState(name))
        #expect(inferrer.mutatesCapturedState(closure))
        #expect(inferrer.mutatedCaptureName(closure) == name)
    }

    private func expectNoWrite(in source: String) throws {
        let closure = try closure(in: source)
        let inferrer = PurityInferrer()
        #expect(inferrer.isPure(closure))
        #expect(inferrer.mutatedCaptureName(closure) == nil)
    }

    // MARK: - Assignment targets

    @Test("an assignment through an optional, a cast, parentheses or super is a write", arguments: [
        ("{ [weak self] item in self?.x = item }", "self"),
        ("{ item in self?.model?.rows[0].x += item }", "self"),
        ("{ item in (label).text = item }", "label"),
        ("{ item in (view as? Label)?.text = item }", "view"),
        ("{ item in super.title = item }", "self"),
    ])
    func wrappedTarget(source: String, name: String) throws {
        try expectWrite(to: name, in: source)
    }

    /// A force unwrap can trap, which `isPure` reports first; only the capture question reaches it.
    @Test("an assignment through a force unwrap is a write")
    func forceUnwrappedTarget() throws {
        let closure = try closure(in: "{ item in label!.text = item }")
        #expect(PurityInferrer().mutatedCaptureName(closure) == "label")
        #expect(PurityInferrer().refutation(for: closure) == .partiality(.forceUnwrap))
    }

    @Test("each element of a tuple target is written", arguments: [
        ("{ item in (a, b) = (item, item) }", "a"),
        ("{ item in var mine = 0; (mine, b) = (item, item); return mine }", "b"),
        ("{ item in (_, (_, self.b)) = (item, (item, item)) }", "self"),
    ])
    func tupleTarget(source: String, name: String) throws {
        try expectWrite(to: name, in: source)
    }

    @Test("a compound assignment is a write, whatever its operator", arguments: [
        "+=", "-=", "&+=", "<<=", "??=", ".&=", ".|=", ".^=",
    ])
    func compoundAssignment(oper: String) throws {
        try expectWrite(to: "total", in: "{ item in total \(oper) item }")
    }

    // MARK: - inout

    @Test("a capture passed inout is written", arguments: [
        ("{ item in swap(&a, &b) }", "a"),
        ("{ item in item.store(in: &cancellables) }", "cancellables"),
        ("{ item in item.hash(into: &self.hasher) }", "self"),
    ])
    func inoutArgument(source: String, name: String) throws {
        try expectWrite(to: name, in: source)
    }

    // MARK: - Mutating calls

    @Test("a standard-library mutating method called on a capture is a write", arguments: [
        ("{ results.append($0) }", "results"),
        ("{ _ in flag.toggle() }", "flag"),
        ("{ self.results.append($0) }", "self"),
        ("{ groups[$0.key, default: []].append($0) }", "groups"),
        ("{ pending?.removeAll() }", "pending"),
        ("{ seen.insert($0).inserted }", "seen"),
        ("{ _ in queue.popLast() ?? 0 }", "queue"),
        ("{ counts.merge($0) { $0 + $1 } }", "counts"),
        ("{ _ in rows.sort { $0.id < $1.id } }", "rows"),
        ("{ results.`append`($0) }", "results"),
        ("{ Store.shared.rows.append($0) }", "Store"),
    ])
    func mutatingCall(source: String, name: String) throws {
        try expectWrite(to: name, in: source)
    }

    @Test("a mutating call inside a nested closure is the outer one's write too")
    func nestedClosure() throws {
        try expectWrite(to: "results", in: "{ group in group.rows.forEach { row in results.append(row) } }")
    }

    // MARK: - Rebinding a capture

    /// `guard let self` gives the captured object its own name back, not a local copy.
    @Test("a capture unwrapped under its own name is still the capture", arguments: [
        ("{ [weak self] item in guard let self else { return }; self.x = item }", "self"),
        ("{ [weak self] item in guard let self = self else { return }; self.rows.append(item) }", "self"),
        ("{ [weak self] item in guard let `self` = self else { return }; self.x = item }", "self"),
        ("{ item in if let cache { cache.count = item } }", "cache"),
    ])
    func unwrappedCapture(source: String, name: String) throws {
        try expectWrite(to: name, in: source)
    }

    // MARK: - Not a captured write

    /// These end in `=` as an assignment does (#59).
    @Test("comparing a capture is not a write", arguments: [
        "==", "!=", "<=", ">=", "===", "!==", "~=", ".==", ".!=", ".<=", ".>=",
    ])
    func comparison(oper: String) throws {
        try expectNoWrite(in: "{ selected \(oper) $0 }")
        try expectNoWrite(in: "{ $0 \(oper) selected }")
    }

    @Test("a write to the closure's own names is not a captured write", arguments: [
        "{ item in var all = [item]; all.append(item); all.sort(); return all }",
        "{ item in var lhs = item; var rhs = item; swap(&lhs, &rhs); (lhs, rhs) = (rhs, lhs); return lhs }",
        "{ group in group.reduce(into: []) { acc, row in acc.append(row) } }",
        "{ group in group.reduce(into: []) { $0.append($1) } }",
        "{ group in func add(_ row: Int, to rows: inout [Int]) { rows.append(row) }; return group }",
        "{ (item: Item?) in if let item { item.count = 1 } }",
        "{ item in var copy = item.draft; if let copy { copy.count = 1 }; return copy }",
        "{ item in var `default` = 0; `default` += item; return `default` }",
        "{ item in var `total` = 0; total += item; return total }",
    ])
    func localWrite(source: String) throws {
        try expectNoWrite(in: source)
    }

    @Test("a call that only reads the capture is not a write", arguments: [
        "{ results.contains($0) }",
        "{ _ in results.sorted() + results.reversed() }",
        "{ item in known.union([item]).subtracting(hidden) }",
        "{ first.merge(with: $0) }",
        "{ item in group.next(after: item) }",
        "{ item in scene.update(item) }",
        "{ prefix.append($0).eraseToAnyPublisher() }",
        "{ item in makeRows().append(item) }",
        "{ item in Totals.merge(item, .zero) }",
        "{ item in Report.Totals.combine(item, .zero) }",
        "{ item in results.count == item }",
    ])
    func readingCall(source: String) throws {
        try expectNoWrite(in: source)
    }
}
