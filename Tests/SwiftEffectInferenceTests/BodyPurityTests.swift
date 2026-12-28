@testable import SwiftEffectInference
import SwiftParser
import SwiftSyntax
import Testing

/// When a function whose calls are all pure is itself inferred `.pure`: `BodyEffectInferrer`'s doc has the rule.
@Suite("BodyEffectInferrer: when a body is pure")
struct BodyPurityTests {
    private static let double = "/// @lint.effect pure\nfunc double(_ number: Int) -> Int { number * 2 }\n"

    /// The effect inferred for the function without parameters named `name`, from all of `files` together.
    private static func effect(of name: String, in files: [String], multiHop: Bool = false) -> Effect? {
        let sources = files.map { Parser.parse(source: $0) }
        var table = EffectSymbolTable()
        for source in sources { table.merge(source: source) }
        table.applyBodyInference(to: sources, multiHop: multiHop) { _ in nil }
        return table.upwardInference(for: FunctionSignature(name: name, argumentLabels: []))?.effect
    }

    @Test("A body that only calls pure functions and keeps to its own variables is pure", arguments: [
        "func f() { double(2) }",
        "func f() -> Int { double(double(2)) }",
        "func f() -> Int { var total = 0; total += double(2); return total }",
        "func f() -> [Int] { var all = [0]; all[0] = double(2); return all }",
        "let f: () -> Int = { double(2) }",
        "func f() -> Int { let sum: Int; sum = double(2); return sum }",
        "func f() -> Int { var total = 0; if total < 1 { total -= double(2) }; return -total }",
        "func f() -> Bool { double(1) == 2 || one === other }",
        "func f() -> Int { var (low, high) = (0, 1); _ = double(2); return low + high }",
        "func f() -> String { double(2); return #function }",
        "func f() -> Int { var size = sizes[double(2)]; size.width = 1; return size.width }",
        "func f() -> Int { guard var n = limit else { return 0 }; n += double(n); return n }",
        "func f() -> Int { if var n = limit { n += double(n); return n }; return 0 }",
        "func f() -> Int { var t = 0; for var n in all { n += double(n); t += n }; return t }",
        "func f() -> Int { var (low, high) = (0, 1); low += double(2); return low + high }",
        "func f() -> Int { let double = double(2); return double }",
        "func f() -> Int { switch s { case .circle(let r): return double(r); default: return 0 } }",
        "func f() -> Int { switch s { case let .box(w, .some(h)): return double(w) + h; default: return 0 } }",
        "func f() -> Int { if case .circle(let r) = s { return double(r) }; return 0 }",
        "func f() -> Int { if case let Shape.circle(r) = s { return double(r) }; return 0 }",
    ])
    func pure(source: String) {
        #expect(Self.effect(of: "f", in: [Self.double + source]) == .pure)
    }

    @Test("Anything else in the body leaves it without an effect", arguments: [
        "func f() { print(double(2)) }",
        "func f() { double(2); launch() }",
        "func f() { double(2); launch { } }",
        "func f() { double(2); func inner() { launch() } }",
        "func f() { total <- double(2) }",
        "func f() { total++; double(2) }",
        "func f() { double(2) |> launch }",
        "func f() { double(2); #launch() }",
        "func f() { #log(double(2)) }",
        "func f() { let double = other; double(2) }",
        "func f() { unsafe total = double(2) }",
        "func f() { Box<Int>.total += double(2) }",
        "func f() { (first ?? second).size = double(2) }",
        "func f() { (first, second).0.size = double(2) }",
        "func f() { [first][0].size = double(2) }",
        "func f() { double(2).size = 1 }",
        "func f() { let note = self.note; note.size = double(2) }",
        "func f() { swap(&total, double(2)) }",
        "func f() { do { var total = 0; total += double(1) }; total += double(2) }",
        "func f() { for total in totals { }; total = double(2) }",
        "func f() { totals.map { total in total }; total = double(2) }",
        "func f() { if var total = other { total += 1 } else { total = double(2) } }",
        "func f() { var note = 1; if let note = other { note.size = double(2) } }",
        "func f() { var note = 1; for note in notes { note.size = double(2) } }",
        "func f() { var note = 1; do { guard let note = other else { return }; note.size = double(2) } }",
        "func f() { var note = 1; switch other { case let note?: note.size = double(2) } }",
        "func f() { switch double(2) { case launch(): break; default: break } }",
        "func f() { let double = other; do { double(2) } }",
        "func f() -> Bool { if let double = other, double(2) == 1 { return true }; return false }",
        "func f() { total += double(2); var total = 0; total += 1 }",
        "func f() { total += double(2) }",
        "func f() { self.total = double(2) }",
        "func f() { totals[0] = double(2) }",
        "func f() { (total, _) = (double(2), 1) }",
        "func f() { double(Date.now.hashValue) }",
        "func f() -> Int { double(number!) }",
        "func f() throws -> Int { double(2) }",
        "func f() async -> Int { double(2) }",
        "func f() { Task { double(2) } }",
        "let f: () -> Void = { print(double(2)) }",
        "let f: () -> Void = { total += double(2) }",
        "let f: () -> Int = { double(number!) }",
        "let f: () -> Int = { double(Date.now.hashValue) }",
        "let f: () -> Void = { double(2) |> launch }",
    ])
    func notPure(source: String) {
        #expect(Self.effect(of: "f", in: [Self.double + source]) == nil)
    }

    @Test("What a parameter brings in counts, and so does a write to one", arguments: [
        "func f(_ total: inout Int) { total += double(2) }",
        "func f(_ note: Note) { note.size = double(2) }",
        "func f(_ pointer: UnsafeMutablePointer<Int>) { pointer.pointee = double(2) }",
        "func f(_ x: Int = launch()) -> Int { double(x) }",
        "func f(double: (Int) -> Int) -> Int { double(2) }",
        "let f: (inout Int) -> Void = { $0 += double(2) }",
        "let f: (Note) -> Void = { note in note.size = double(2) }",
        "let f: ((Int) -> Int) -> Int = { double in double(2) }",
    ])
    func parameters(source: String) {
        let tree = Parser.parse(source: Self.double + source)
        var table = EffectSymbolTable.build(from: tree)
        table.applyBodyInference(to: [tree]) { _ in nil }
        #expect(table.upwardInferredEffects.isEmpty)
    }

    @Test("One body that isn't pure is enough for its name, in any file and either order", arguments: [
        "struct B { func f() { print(1) } }",
        "struct B { func f() { launch() } }",
        "struct B { func f() { total += 1 } }",
        "struct B { let f: () -> Void = { print(1) } }",
        "struct B { let f = { launch() } }",
        "struct B { func f(late: Bool = false) { launch() } }",
        "struct B { func f(_ late: Bool...) { launch() } }",
        "struct B { func f(action: () -> Void) { launch() } }",
        "struct B {\n/// @lint.effect non_idempotent\nlet f = { launch() }\n}",
        "struct B {\n/// @lint.effect observational\nfunc f(late: Bool) {}\n}",
    ])
    func sameSignature(other: String) {
        let first = "struct A { func f() { double(2) } }\nfunc caller() { f() }"
        let whole = Self.double + first
        for files in [[whole + "\n" + other], [whole, other], [other, whole]] {
            #expect(Self.effect(of: "f", in: files, multiHop: true) == nil)
            #expect(Self.effect(of: "caller", in: files, multiHop: true) == nil)
        }
    }

    @Test("A requirement without a body doesn't count against the signature")
    func protocolRequirement() {
        let source = "protocol Sized { func f() }\nstruct A { func f() { double(2) } }"
        #expect(Self.effect(of: "f", in: [Self.double + source]) == .pure)
    }

    @Test("Others with the name that are pure too don't count against it", arguments: [
        "struct B {\n/// @lint.effect pure\nfunc f(late: Bool) {}\n}",
        "struct B { func f(late: Bool = false) -> Int { double(3) } }",
        "struct B { let f = { double(3) } }",
    ])
    func otherPure(other: String) {
        #expect(Self.effect(of: "f", in: [Self.double + "struct A { func f() { double(2) } }", other]) == .pure)
    }

    @Test("A variable passed inout to a pure function has to be the function's own")
    func passedInout() {
        let read = "/// @lint.effect pure\nfunc read(_ number: inout Int) -> Int { number }\n"
        #expect(Self.effect(of: "f", in: [read + "func f() { read(&total) }"]) == nil)
        #expect(Self.effect(of: "f", in: [read + "func f() { var total = 0; read(&total) }"]) == .pure)
    }

    @Test("A closure's capture isn't a variable of the function's own")
    func captureList() {
        let each = "/// @lint.effect pure\nfunc each(_ body: () -> Void) {}\n"
        let source = "func f() { var note = 1; each { [note = other] in note.size = 2 } }"
        #expect(Self.effect(of: "f", in: [each + source]) == nil)
    }

    @Test("A Task, or a call named like one, doesn't hide what is in it")
    func skippedClosures() {
        let source = "/// @lint.effect pure\nfunc task(_ body: () -> Void) {}\nfunc f() { task { launch() } }"
        #expect(Self.effect(of: "f", in: [source]) == nil)
    }

    @Test("A body that isn't pure doesn't take away an effect another one has")
    func higherEffectStays() {
        let source = """
        /// @lint.effect observational
        func note() {}
        struct A { func f() { note() } }
        struct B { func f() { print(1) } }
        struct C { func f() { double(2) } }
        """
        #expect(Self.effect(of: "f", in: [Self.double + source]) == .observational)
    }

    @Test("Following calls, a chain is pure as far as each step is")
    func chain() {
        let files = [
            "func a() { b() }",
            "func b() { c() }",
            Self.double + "func c() { double(2) }",
            "func d() { a(); e() }",
        ]
        for order in [files, files.reversed()] {
            for name in ["a", "b", "c"] { #expect(Self.effect(of: name, in: order, multiHop: true) == .pure) }
            #expect(Self.effect(of: "d", in: order, multiHop: true) == nil)
        }
        #expect(Self.effect(of: "b", in: files) == nil)
    }

    @Test("inferEffects settles it for the one file it is given")
    func singleFile() {
        let source = Parser.parse(source: """
        struct A { func f() { double(2) }; func g() { double(2) } }
        struct B { func f() { print(1) } }
        """)
        let inferred = BodyEffectInferrer.inferEffects(in: source) { call in
            call.calledExpression.referenceBaseName == "double" ? BodyInference(effect: .pure, depth: 0) : nil
        }
        #expect(inferred.keys.map(\.name) == ["g"])
    }
}
