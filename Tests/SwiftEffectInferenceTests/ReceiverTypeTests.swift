import SwiftEffectInference
import SwiftParser
import SwiftSyntax
import Testing

/// Which type `ReceiverShapes` finds for the receiver of the one call of `append`.
@Suite("ReceiverShapes — what the file says about a receiver")
struct ReceiverTypeTests {

    private static func type(in source: String) throws -> ResolvedReceiverType {
        let finder = AppendFinder(viewMode: .sourceAccurate)
        finder.walk(Parser.parse(source: source))
        return ReceiverShapes.resolve(receiverOf: try #require(finder.call))
    }

    private final class AppendFinder: SyntaxVisitor {
        var call: FunctionCallExprSyntax?

        override func visit(_ node: FunctionCallExprSyntax) -> SyntaxVisitorContinueKind {
            let member = node.calledExpression.as(MemberAccessExprSyntax.self)
            if member?.declName.baseName.text == "append" { call = node }
            return .visitChildren
        }
    }

    private static let array = ResolvedReceiverType.stdlibCollection("Array")

    @Test("A variable has the type of its first value", arguments: [
        ("[Int]()", array), ("[Int].init()", array), ("Array<Int>.init()", array), ("[[Int]]()", array),
        ("[String: Int]()", .stdlibCollection("Dictionary")), ("Set<Int>.init()", .stdlibCollection("Set")),
        ("(list)", array), ("list + [1]", array), ("other() + [1]", array),
        ("text + name", .stdlibCollection("String")),
        ("list ?? []", array), ("other() ?? []", array), ("other() ?? list", array),
        ("other() ?? other()", .unresolved),
        ("other() as [Int]", array), ("other() as! [Int]", array), ("(other() as? [Int])!", array),
        ("try other() as [Int]", array), ("try! [1]", array), ("(try? [1])!", array), ("await [1]", array),
        ("other() as? [Int]", .stdlibCollection("Optional")), ("try? [1]", .stdlibCollection("Optional")),
        ("queue ?? []", .named("Queue")), ("queue + [1]", array), ("list - [1]", .unresolved),
        ("list == [1]", .unresolved), ("isOn ? list : [1]", .unresolved), ("([1], 2)", .unresolved),
        ("other()", .unresolved), ("other.list", .unresolved), ("other.make()", .unresolved),
        ("Kit.Queue()", .unresolved), (".init()", .unresolved), ("missing", .unresolved),
    ])
    func firstValue(value: String, expected: ResolvedReceiverType) throws {
        let source = """
        func go(list: [Int], queue: Queue, name: String, text: String) { var made = \(value); made.append(1) }
        """
        #expect(try Self.type(in: source) == expected)
    }

    @Test("A part of a collection has the type of its elements", arguments: [
        ("groups[1, default: []]", array), ("groups[1]!", array), ("groups[1]?", array),
        ("queues[1, default: []]", .named("Queue")), ("other[1, default: []]", .unresolved),
        ("other[1, default: make()]", .unresolved), ("other[1, fallback: []]", .unresolved),
        ("lists[0]", array), ("lists[count - 1]", array), ("lists[1...]", .unresolved), ("lists[0..<1]", .unresolved),
        ("lists[safe: 0]", .unresolved), ("nested[1, default: [:]][2, default: []]", array),
        ("text[0]", .unresolved), ("sets[0]", .stdlibCollection("Set")), ("generic[1]!", array),
        ("lists[0, 1]", .unresolved), ("optional!", array), ("optional?", array), ("implicit", array),
        ("all", array), ("queues[1]!", .named("Queue")),
    ])
    func element(receiver: String, expected: ResolvedReceiverType) throws {
        let source = """
        func go(
            groups: [Int: [Int]], queues: [Int: Queue], lists: [[Int]], text: String, sets: Array<Set<Int>>,
            nested: [Int: [Int: [Int]]], generic: Dictionary<Int, [Int]>, optional: [Int]?, implicit: [Int]!,
            all: Int...
        ) { \(receiver).append(1) }
        """
        #expect(try Self.type(in: source) == expected)
    }

    @Test("The elements are known from a first value too", arguments: [
        ("[[1], [2]]", "made[0]", array), ("[[Int]]()", "made[0]", array), ("[1: [2]]", "made[1]!", array),
        ("[Int: [Int]]()", "made[1]!", array), ("Dictionary<Int, [Int]>()", "made[1]!", array),
        ("Array(repeating: [], count: 3)", "made[0]", array),
        ("Array(repeating: Queue(), count: 3)", "made[0]", .named("Queue")),
        ("Dictionary(grouping: names, by: \\.count)", "made[1]!", array), ("[]", "made[0]", .unresolved),
        ("[Int?]()", "made[0]", .stdlibCollection("Optional")), ("[Queue]()", "made[0]", .named("Queue")),
        ("Array(names)", "made[0]", .unresolved), ("[[1]]", "made[0]", array),
    ])
    func elementOfFirstValue(value: String, receiver: String, expected: ResolvedReceiverType) throws {
        #expect(try Self.type(in: "func go() { var made = \(value); \(receiver).append(1) }") == expected)
    }

    @Test("A property is looked up in its type, wherever that is in the file", arguments: [
        ("struct Report { var lines: [Int] }", array), ("struct Report { var lines = [Int]() }", array),
        ("struct Report { var lines: Queue }", .named("Queue")),
        ("struct Report {}\nextension Report { var lines: [Int] { get { [] } set {} } }", array),
        ("enum Kit { struct Report { var lines: [Int] } }", array),
        ("enum Kit { enum Report {} }\nextension Kit.Report { var lines: [Int] { get { [] } set {} } }", array),
        ("struct Report {\n#if DEBUG\nvar lines: [Int]\n#else\nvar lines: Queue\n#endif\n}", .unresolved),
        ("struct Report {\n#if DEBUG\nvar lines: Queue\n#else\nvar lines: [Int]\n#endif\n}", .unresolved),
        ("struct Report {\n#if DEBUG\nvar lines: [Int]\n#endif\n}", array),
        ("#if DEBUG\nstruct Report { var lines: [Int] }\n#endif", array),
        ("struct Report { static var lines: [Int] = [] }", .unresolved), ("struct Report {}", .unresolved),
        ("struct Other { var lines: [Int] }", .unresolved), ("struct Report { var lines = load() }", .unresolved),
        ("enum A { struct Report { var lines: [Int] } }\nenum B { struct Report { var lines: Queue } }", .unresolved),
        ("enum A { struct Report { var lines: [Int] } }\nenum B { struct Report { var lines: [Int] } }", array),
    ])
    func property(declaration: String, expected: ResolvedReceiverType) throws {
        for function in [
            "func go(report: Report) { report.lines.append(1) }",
            "func go() { var report = Report(); report.lines.append(1) }",
            "func go(reports: [Report]) { for report in reports { report.lines.append(1) } }",
            "struct Page { var report: Report; func go() { self.report.lines.append(1) } }",
            "struct Page { let report = Report(); func go() { report.lines.append(1) } }",
        ] {
            #expect(try Self.type(in: declaration + "\n" + function) == expected)
        }
    }

    @Test("A type finds its own properties in its other declarations", arguments: ["lines", "self.lines"])
    func ownProperty(receiver: String) throws {
        let use = "extension Report { func go() { \(receiver).append(1) } }"
        #expect(try Self.type(in: "struct Report { var lines = [Int]() }\n" + use) == Self.array)
        #expect(try Self.type(in: "struct Report { static var lines = [Int]() }\n" + use) == Self.array)
        #expect(try Self.type(in: "struct Other { var lines = [Int]() }\n" + use) == .unresolved)
        let inner = "struct Page { var lines = load(); func go() { \(receiver).append(1) } }"
        #expect(try Self.type(in: "struct Report { var lines: [Int]; \(inner) }") == .unresolved)
    }

    @Test("A variable is found in whatever block it is in", arguments: [
        "switch mode { case .one: var list = [1]; list.append(1) }", "defer { var list = [1]; list.append(1) }",
        "var list = [1]; switch mode { default: list.append(1) }", "do { var list = [1]; list.append(1) } catch {}",
        "var other, list, last: [Int]; list.append(1)", "var list = [1], count = list.append(1)",
        "var list: [Int]; list = load(); list.append(1)",
        "\n#if DEBUG\nvar list = [1]\n#else\nvar list = [2]\n#endif\nlist.append(1)",
        "\n#if DEBUG\nvar list = [1]\nlist.append(1)\n#endif\n",
        "guard var list = groups[1] else { return }; list.append(1)", "if var list = optional { list.append(1) }",
        "guard var optional else { return }; optional.append(1)", "if var optional { optional.append(1) }",
        "if let list = optional, list.append(1) {}", "while var list = groups[1] { list.append(1) }",
        "if var list: [Int] = load() { list.append(1) }",
        "for var list in lists { list.append(1) }", "for list in lists { list.append(1) }",
        "run { (list: [Int]) in list.append(1) }", "run { [list = [1]] in list.append(1) }",
        "let list = [1]; run { [list] in list.append(1) }", "let list = [1]; run { list.append(1) }",
        "names.reduce(into: []) { $0.append($1) }", "names.reduce(into: [], { $0.append($1) })",
        "names.reduce(into: [Int]()) { list, name in list.append(name) }",
        "names.reduce(into: [Int]()) { (list, name) in list.append(name) }",
        "names.reduce(into: [:]) { $0[$1, default: []].append(1) }",
    ])
    func found(body: String) throws {
        let parameters = "optional: [Int]?, groups: [Int: [Int]], lists: [[Int]]"
        #expect(try Self.type(in: "func go(\(parameters)) { \(body) }") == Self.array)
        let getter = "var page: Int { let optional: [Int]?, groups: [Int: [Int]], lists: [[Int]]; do { \(body) } }"
        #expect(try Self.type(in: getter) == Self.array)
    }

    @Test("A declaration that doesn't say its type still hides one further out", arguments: [
        "let list = load(); list.append(1)", "run { list in list.append(1) }", "run { (list) in list.append(1) }",
        "run { item, list in list.append(1) }", "names.reduce(into: []) { found, list in list.append(1) }",
        "names.reduce([]) { list, name in list.append(1) }", "names.collect(into: []) { list, name in list.append(1) }",
        "if let list = load() { list.append(1) }", "guard let list = load() else { return }; list.append(1)",
        "if case .some(let list) = load() { list.append(1) }", "for list in load() { list.append(1) }",
        "for (list, count) in [([1], 2)] { list.append(1) }", "switch load() { case .one(let list): list.append(1) }",
        "let (list, count) = ([1], 2); list.append(1)", "do {} catch let list { list.append(1) }",
        "\n#if DEBUG\nvar list = [1]\n#else\nvar list = load()\n#endif\nlist.append(1)",
        "run { [list = load()] in list.append(1) }", "let list = list2; let list2 = list; list.append(1)",
        "var list, other = 1, last: [Int]; list.append(1)", "run { $0.append(1) }",
        "names.reduce(into: []) { $1.append(1) }", "run { run { $0.append(1) } }",
    ])
    func hidden(body: String) throws {
        let source = "struct Page { var list = [1]; func go() { \(body) } }"
        #expect(try Self.type(in: source) == .unresolved)
    }

    @Test("A declaration that isn't seen from the call hides nothing", arguments: [
        "list.append(1); let list = load()", "run { let list = load() }; list.append(1)",
        "if let list = load() {} else { list.append(1) }", "run { list in }; list.append(1)",
        "let list = list; list.append(1)", "if let list = load(list.append(1)) {}",
        "if var list { list.append(1) }", "run { [list = load(list.append(1))] in }",
        "if let list = [1], let list = load(list.append(1)) {}",
        "if let list = load(), let list = [1] { list.append(1) }",
        "if let first = load(), let list = load(), first {}; list.append(1)",
    ])
    func notHidden(body: String) throws {
        #expect(try Self.type(in: "struct Page { var list = [1]; func go() { \(body) } }") == Self.array)
    }

    @Test("What belongs to the caller, or to the whole file, isn't found", arguments: [
        "func go(list: inout [Int]) { list.append(1) }", "func go(lists: inout [[Int]]) { lists[0].append(1) }",
        "func go(page: inout Page) { page.lines.append(1) }", "func go(page: inout Page?) { page?.lines.append(1) }",
        "func go(page: inout Page?) { (page!).lines.append(1) }",
        "func go() { run { (list: inout [Int]) in list.append(1) } }",
        "init(list: inout [Int]) { list.append(1) }", "func go() { shared.append(1) }",
        "func go(list: inout [Int]) { func add() { list.append(1) } }",
    ])
    func callers(function: String) throws {
        let shared = "var shared: [Int] = []"
        let source = "struct Page { var lines: [Int] }\n\(shared)\n#if DEBUG\n\(shared)\n#endif\n"
        #expect(try Self.type(in: source + function) == .unresolved)
    }

    @Test("A parameter of an initializer or subscript, and an enum's own variables")
    func otherDeclarations() throws {
        #expect(try Self.type(in: "struct Page { init(list: [Int]) { list.append(1) } }") == Self.array)
        #expect(try Self.type(in: "struct Page { subscript(list: [Int]) -> Int { list.append(1) } }") == Self.array)
        #expect(try Self.type(in: "func go(groups: [Int: [Int]]) { for list in groups { list.append(1) } }")
            == .unresolved)
        // They are static, so everyone shares them.
        for receiver in ["list", "self.list"] {
            let add = "static func add() { \(receiver).append(1) }"
            #expect(try Self.type(in: "enum Store { static var list: [Int] = []; \(add) }") == .unresolved)
        }
    }

    @Test("A copy of the caller's value is the function's own")
    func copyOfInout() throws {
        #expect(try Self.type(in: "func go(list: inout [Int]) { var copy = list; copy.append(1) }") == Self.array)
        #expect(try Self.type(in: "func go(list: inout [Int]?) { if var list { list.append(1) } }") == Self.array)
    }

    @Test("Variables made from each other in a circle, or from very many, come to an end")
    func circle() throws {
        let page = "struct Page { var first = second; var second = first; func go() { first.append(1) } }"
        #expect(try Self.type(in: page) == .unresolved)
        let steps = (1 ... 30).map { step in
            "var made\(step) = " + Array(repeating: "made\(step - 1)", count: 99).joined(separator: " ?? ")
        }
        let body = (["var made0 = load()"] + steps + ["made30.append(1)"]).joined(separator: "\n")
        #expect(try Self.type(in: "func go() { \(body) }") == .unresolved)
    }
}
