import SwiftEffectInference
import SwiftParser
import SwiftSyntax
import Testing

/// Whether `ReceiverShapes` tells a collection that a function or its type owns from one that others see too.
@Suite("ReceiverShapes — whose collection it is")
struct ReceiverOwnerTests {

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

    @Test("Others can see a property of an object, unless the function has made the object", arguments: [
        "final class Box { var items: [Int] = [] }", "actor Box { var items: [Int] = [] }",
        "protocol Box: AnyObject { var items: [Int] { get set } }", "class Box {}\nextension Box { var items: [Int] }",
        "extension Box { var items: [Int] { get { [] } set {} } }",
        "enum A { struct Box { var items: [Int] } }\nenum B { class Box { var items: [Int] } }",
    ])
    func object(declaration: String) throws {
        for function in [
            "func go(box: Box) { box.items.append(1) }", "func go(box: Box?) { box?.items.append(1) }",
            "func go(box: Box?) { box!.items.append(1) }", "func go(boxes: [Box]) { boxes[0].items.append(1) }",
            "func go(boxes: [Box]) { for box in boxes { box.items.append(1) } }",
            "func go() { let box: Box = .shared; box.items.append(1) }",
            "func go() { let box = load() as Box; box.items.append(1) }",
            "func go() { let box: Box = load(); box.items.append(1) }",
            "func go(other: Box) { let box = other; box.items.append(1) }",
            "struct Page { weak var box: Box?; func go() { box?.items.append(1) } }",
            "struct Page { let box = Box(); func go() { box.items.append(1) } }",
            "struct Page { let box = Box(); func go() { self.box.items.append(1) } }",
            "struct Page { var box: Box }\nfunc go() { var page = Page(); page.box.items.append(1) }",
            "func go(box: Box) { box.items[0].append(1) }",
        ] {
            #expect(try Self.type(in: declaration + "\n" + function) == .unresolved, "\(function)")
        }
        // It can stand for another object later. Of a type from elsewhere, a `var` is likely to be a struct.
        let changed = "func go(other: Box) { var box = Box(); box = other; box.items.append(1) }"
        if !declaration.hasPrefix("extension") {
            #expect(try Self.type(in: declaration + "\n" + changed) == .unresolved)
        }
        let conditional = "func go() { if var box = Box() { box = .shared; box.items.append(1) } }"
        if !declaration.hasPrefix("extension") {
            #expect(try Self.type(in: declaration + "\n" + conditional) == .unresolved)
        }
        // What is copied from it is the function's own.
        let copy = "func go(box: Box) { var items = box.items; items.append(1) }"
        if !declaration.contains("enum") { #expect(try Self.type(in: declaration + "\n" + copy) == Self.array) }
    }

    @Test("An object that the function has made is its own", arguments: [
        "let box = Box(); box.items.append(1)", "let box = Box.init(); box.items.append(1)",
        "let box = try Box(); box.items.append(1)", "let box = try await Box(); box.items.append(1)",
        "let box: Box = Box(); box.items.append(1)",
        "guard let box = Box() else { return }; box.items.append(1)", "if let box = Box() { box.items.append(1) }",
        "let box = Box(); run { box.items.append(1) }",
    ])
    func madeObject(body: String) throws {
        let source = "final class Box { var items: [Int] = [] }\nfunc go() async throws { \(body) }"
        #expect(try Self.type(in: source) == Self.array)
    }

    @Test("A value's property can still be stored elsewhere", arguments: [
        ("var items: [Int]", array), ("private(set) var items: [Int]", array), ("@MainActor var items: [Int]", array),
        ("var items: [Int] { get { [] } set {} }", array), ("@available(macOS 15, *) var items: [Int]", array),
        ("@Binding var items: [Int]", .unresolved), ("@State private var items: [Int]", .unresolved),
        ("var items: [Int] { get { [] } nonmutating set {} }", .unresolved),
        ("\n#if DEBUG\n@Binding var items: [Int]\n#endif\n", .unresolved),
    ])
    func storedElsewhere(property: String, expected: ResolvedReceiverType) throws {
        let declaration = "struct Page { \(property) }\n"
        #expect(try Self.type(in: declaration + "func go() { var page = Page(); page.items.append(1) }") == expected)
        let parent = "final class Coordinator { var parent: Page; func go() { parent.items.append(1) } }"
        #expect(try Self.type(in: declaration + parent) == expected)
    }

    @Test("A default value doesn't make a dictionary the function's own", arguments: [
        "func go() { shared[1, default: []].append(1) }", "func go() { missing[1, default: []].append(1) }",
        "func go() { Registry.shared.groups[1, default: []].append(1) }",
        "func go(bus: Bus) { bus.groups[1, default: []].append(1) }",
        "func go() { let bus = Bus.shared; bus.groups[1, default: []].append(1) }",
        "func go() { delegate?.groups[1, default: []].append(1) }",
        "func go() { registry().groups[1, default: []].append(1) }",
        "func go() { registry()[1, default: []].append(1) }",
        "func go() { lock.withLock { $0[1, default: []].append(1) } }",
        "func go() { lock.withLock { $0.groups[1, default: []].append(1) } }",
        "func go() { lock.withLock { state in state.groups[1, default: []].append(1) } }",
        "func go() { lock.withLock { (state) in state[1, default: []].append(1) } }",
        "func go() { visit { item, state in state[1, default: []].append(1) } }",
        "func go(groups: inout Groups) { groups[1, default: []].append(1) }",
        "extension Dictionary { mutating func go() { self[1, default: []].append(1) } }",
        "extension Page { func go() { self.groups[1, default: []].append(1) } }",
        "struct Page { static var groups = load(); func go() { Self.groups[1, default: []].append(1) } }",
        "struct Page { func go() { guard let self else { return }; self[1, default: []].append(1) } }",
    ])
    func sharedDictionary(function: String) throws {
        #expect(try Self.type(in: "var shared: [Int: [Int]] = [:]\n" + function) == .unresolved)
    }

    @Test("An object can have a subscript with a default value")
    func objectWithSubscript() throws {
        let bus = "final class Bus { subscript(key: Int, default value: [Int]) -> [Int] { get { [] } set {} } }\n"
        for body in [
            "func go(bus: Bus) { bus[1, default: []].append(1) }",
            "func go(buses: [Bus]) { buses[0][1, default: []].append(1) }",
            "func go() { let bus: Bus = .shared; bus[1, default: []].append(1) }",
            "struct Page { var bus: Bus }\nfunc go() { var page = Page(); page.bus[1, default: []].append(1) }",
        ] {
            #expect(try Self.type(in: bus + body) == .unresolved)
        }
        #expect(try Self.type(in: bus + "func go() { let bus = Bus(); bus[1, default: []].append(1) }") == Self.array)
    }

    @Test("An object that is made only in some builds isn't the function's own")
    func conditionalObject() throws {
        for (first, second) in [("Box()", "other"), ("other", "Box()"), ("Box()", "Box()")] {
            let source = """
            final class Box { var items: [Int] = [] }
            func go(other: Box) {
            #if DEBUG
            let box: Box = \(first)
            #else
            let box: Box = \(second)
            #endif
            box.items.append(1)
            }
            """
            #expect(try Self.type(in: source) == (first == second ? Self.array : .unresolved))
        }
    }

    @Test("A dictionary of the function's or type's own can have a type from elsewhere", arguments: [
        "func go() { var groups = load(); groups[1, default: []].append(1) }",
        "func go() { var groups: Groups = [:]; groups[1, default: []].append(1) }",
        "func go() { var page = Page(); page.groups[1, default: []].append(1) }",
        "func go() { if var groups = load() { groups[1, default: []].append(1) } }",
        "func go() { names.reduce(into: load()) { $0[1, default: []].append(1) } }",
        "struct Page { var groups = load(); func go() { groups[1, default: []].append(1) } }",
        "struct Page { var groups: Groups; func go() { self.groups[1, default: []].append(1) } }",
        "struct Book { var page: Page; func go() { page.groups[1, default: []].append(1) } }\n"
            + "struct Page { var groups: Groups }",
    ])
    func ownDictionary(source: String) throws {
        #expect(try Self.type(in: source) == Self.array)
    }

    @Test("A type isn't taken for another of the same name")
    func sameName() throws {
        let inherited = """
        struct First { final class Coordinator: Base { func go() { items.append(1) } } }
        struct Second { final class Coordinator { var items = [1] } }
        """
        #expect(try Self.type(in: inherited) == .unresolved)
        let page = "struct Page { func go() { items.append(1) } }"
        for local in ["func go() { \(page) }", "let go = { \(page) }", "var go: Int { \(page) }"] {
            #expect(try Self.type(in: "struct Page { var items = [1] }\n\(local)") == .unresolved)
        }
        let nested = """
        extension First.Page { func go() { items.append(1) } }
        struct First { struct Page { var items = [1] } }
        """
        #expect(try Self.type(in: nested) == Self.array)
        let generic = "struct Page { var items: [Int] }\nfunc go<Page: Paged>(page: Page) { page.items.append(1) }"
        #expect(try Self.type(in: generic) == .unresolved)
    }

    @Test("`Self` is the type around it", arguments: [
        "struct Plan { var items: [Int] = []; static func make() { var plan = Self(); plan.items.append(1) } }",
        "struct Plan { var items: [Int] = [] }\nextension Plan { func go(plan: Self) { plan.items.append(1) } }",
    ])
    func selfType(source: String) throws {
        #expect(try Self.type(in: source) == Self.array)
    }
}
