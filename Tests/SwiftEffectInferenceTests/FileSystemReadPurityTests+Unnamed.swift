@testable import SwiftEffectInference
import SwiftParser
import SwiftSyntax
import Testing

// Reads beyond a call that names its type: an implicit `.init`, an initializer passed as a
// function, and the types that read.
extension FileSystemReadPurityTests {

    // MARK: - A read that names no type

    @Test("an implicit .init reads a file when its context declares a reading type", arguments: [
        ("func f(_ u: URL) -> Data? { let d: Data? = try? .init(contentsOf: u); return d }", "Data(contentsOf:)"),
        ("func f(_ u: URL) -> Data? { try? .init(contentsOf: u) }", "Data(contentsOf:)"),
        ("func f(_ u: URL) -> Foundation.Data? { return try? .init(contentsOf: u) }", "Data(contentsOf:)"),
        ("func f(_ u: URL) -> Data { (try? .init(contentsOf: u)) ?? Data() }", "Data(contentsOf:)"),
        ("func f(_ u: URL, _ d: Data?) -> Data? { d ?? (try? .init(contentsOf: u)) }", "Data(contentsOf:)"),
        ("func f(_ u: URL, _ b: Bool) -> String? { b ? nil : try? .init(contentsOf: u) }", "String(contentsOf:)"),
        ("func f(_ u: URL) -> [Data?] { [try? .init(contentsOf: u)] }", "Data(contentsOf:)"),
        ("func f(_ u: URL) -> Int { if let d: Data = try? .init(contentsOf: u) { d.count } else { 0 } }",
         "Data(contentsOf:)"),
        ("func f(_ u: URL) -> Int { guard let d: Data = try? .init(contentsOf: u) else { return 0 }; return d.count }",
         "Data(contentsOf:)"),
    ])
    func implicitRead(source: String, read: String) throws {
        #expect(try inferrer.refutation(for: firstFunction(in: source)) == .fileRead(read), "\(source)")
    }

    /// The property's type is in the package's facts, not in the function.
    @Test("an implicit .init assigned to a stored property reads as the property's type")
    func implicitReadIntoProperty() throws {
        let tree = Parser.parse(source: """
        final class Cache {
            var data: Data?
            var bytes: Blob?
            func load(_ u: URL) { data = try? .init(contentsOf: u) }
            func copy(_ o: Blob) { bytes = .init(contentsOf: o) }
        }
        """)
        let cache = try #require(tree.statements.first?.item.as(ClassDeclSyntax.self))
        let functions = cache.memberBlock.members.compactMap { $0.decl.as(FunctionDeclSyntax.self) }
        let informed = PurityInferrer(constructionFacts: .build(from: [tree]))
        #expect(functions.map { informed.refutation(for: $0) } == [.fileRead("Data(contentsOf:)"), nil])
    }

    @Test("an implicit .init of a type that is not a reading one is not a read", arguments: [
        "func f(_ o: Blob) -> Other.Data { .init(contentsOf: o) }",
        "func f(_ o: Blob) -> Buffer { let b: Buffer = .init(contentsOf: o); return b }",
        "func f(_ o: Blob) -> Buffer { .init(contentsOf: o) ?? Buffer() }",
        "func f(_ o: Blob) -> [Data] { .init(contentsOf: o) }",
        "func f(_ o: Blob) -> Int { if let b: Buffer = .init(contentsOf: o) { b.count } else { 0 } }",
        // The result is a `String`; what the comparison's operand is, the syntax does not say.
        "func f(_ o: Blob, _ b: Buffer) -> String { .init(contentsOf: o) ?? b == b ? \"a\" : \"b\" }",
    ])
    func implicitInitOfAnotherType(source: String) throws {
        #expect(try inferrer.refutation(for: firstFunction(in: source)) == nil, "\(source)")
    }

    /// Known misses, chosen over refuting every `.init(contentsOf:)`: a collection type of the
    /// package's own may have one, and here nothing read by this oracle says what is built.
    @Test("an implicit .init whose type is not worked out is left pure", arguments: [
        "func f(_ u: URL) -> Int { count(try? .init(contentsOf: u)) }",
        "func f(_ us: [URL]) -> [Data] { us.compactMap { try? .init(contentsOf: $0) } }",
        "func f(_ us: [URL]) -> [Data] { us.compactMap { u -> Data? in try? .init(contentsOf: u) } }",
        "func f(_ u: URL) -> Int { let d = (try? .init(contentsOf: u)) as Data?; return d?.count ?? 0 }",
        "func f(_ u: URL) -> Data? { var d: Data?; d = try? .init(contentsOf: u); return d }",
    ])
    func implicitReadNotSeen(source: String) throws {
        #expect(try inferrer.refutation(for: firstFunction(in: source)) == nil, "\(source)")
    }

    // MARK: - The initializer as a function

    @Test("a reading initializer passed as a function is a read", arguments: [
        ("func f(_ us: [URL]) -> [String]? { try? us.map(String.init(contentsOf:)) }", "String(contentsOf:)"),
        ("func f(_ us: [URL]) -> [Data]? { try? us.map(Data.init(contentsOf:)) }", "Data(contentsOf:)"),
        ("func f(_ us: [URL]) -> [String]? { try? us.map(Swift.String.init(contentsOf:)) }", "String(contentsOf:)"),
        ("func f(_ us: [URL]) -> [NSImage] { us.compactMap(NSImage.init(contentsOf:)) }", "NSImage(contentsOf:)"),
        ("func f(_ u: URL) -> Data? { let read = Data.init(contentsOf:options:); return try? read(u, []) }",
         "Data(contentsOf:)"),
        ("func f(_ u: URL) -> String? { try? String.init(contentsOf:)(u) }", "String(contentsOf:)"),
    ])
    func readPassedAsFunction(source: String, read: String) throws {
        #expect(try inferrer.refutation(for: firstFunction(in: source)) == .fileRead(read), "\(source)")
    }

    @Test("another function with the label is not a read", arguments: [
        "func f(_ os: [Blob]) -> [Other.Data] { os.map(Other.Data.init(contentsOf:)) }",
        "func f(_ os: [Blob]) -> [Int] { os.map(Data.merged(contentsOf:)) }",
        "func f(_ xs: [Int]) -> [String] { xs.map(String.init) }",
        "func f(_ xs: [Int]) -> [String] { xs.map(String.init(describing:)) }",
    ])
    func functionThatIsNotARead(source: String) throws {
        #expect(try inferrer.refutation(for: firstFunction(in: source)) == nil, "\(source)")
    }

    // MARK: - The types that read

    /// Each was run against a file and against a missing one: the first gives a value, the second
    /// `nil` or an error.
    @Test("every type whose init(contentsOf:) reads is known", arguments: [
        "String", "Data", "AttributedString",
        "NSString", "NSMutableString", "NSData", "NSMutableData", "NSPurgeableData",
        "NSArray", "NSMutableArray", "NSDictionary", "NSMutableDictionary",
        "NSAttributedString", "NSMutableAttributedString", "XMLDocument", "XMLDTD",
        "Foundation.NSMutableData", "AppKit.NSImage", "UIKit.NSTextStorage",
        "NSTextStorage", "NSImage", "NSImageRep", "NSSound",
    ])
    func readingType(type: String) throws {
        let function = try firstFunction(in: "func f(_ u: URL) -> Any? { try? \(type)(contentsOf: u) }")
        let name = try #require(type.split(separator: ".").last)
        #expect(inferrer.refutation(for: function) == .fileRead("\(name)(contentsOf:)"))
    }

    /// `XMLParser` opens its file in `parse()`, and `NSItemProvider` when an item is loaded: both
    /// build a value for a missing file.
    @Test("a type that keeps the URL for later does not read it in its initializer", arguments: [
        "func f(_ u: URL) -> XMLParser? { XMLParser(contentsOf: u) }",
        "func f(_ u: URL) -> NSItemProvider? { NSItemProvider(contentsOf: u) }",
    ])
    func initializerThatDoesNotRead(source: String) throws {
        #expect(try inferrer.refutation(for: firstFunction(in: source)) == nil, "\(source)")
    }
}
