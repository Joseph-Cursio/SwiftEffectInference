@testable import SwiftEffectInference
import SwiftParser
import SwiftSyntax
import Testing

/// What classifying a call costs, on the shape that once made it cost the call's depth.
///
/// A call's position is its first token's, and in a member chain `x.a().a()…` that token is at the
/// bottom of the chain. The classifier located every call before asking whether it was a source,
/// so classifying a chain was quadratic in its length — and `PurityInferrer` classifies every call
/// in every body it checks. Found downstream: in SwiftProjectLint, every rule that reads purity took
/// ~5.5 s on an 8,000-link chain, nearly all of it descending to first tokens.
///
/// **The ratio is the assertion**, as in `PurityInferrerPerformanceTests`: a millisecond figure is
/// a measurement of the machine, and the relationship between two lengths is not.
///
/// **One test at a time:** side by side, the two can slow each other's long chain to twice its cost for
/// a whole run, which no number of timings averages out.
@Suite("NondeterminismSources — cost budget", .serialized)
struct NondeterminismSourcesCostTests {

    /// Every call in `_ = x.a().a()…`, none of which is a source.
    static func chainCalls(links: Int) -> [FunctionCallExprSyntax] {
        final class Collector: SourceAccurateSyntaxVisitor {
            var calls: [FunctionCallExprSyntax] = []

            override func visit(_ node: FunctionCallExprSyntax) -> SyntaxVisitorContinueKind {
                calls.append(node)
                return .visitChildren
            }
        }
        let collector = Collector()
        collector.walk(Parser.parse(source: "_ = x" + String(repeating: ".a()", count: links)))
        return collector.calls
    }

    /// Every member access in `_ = Node.current.current…`, none of which is a source: each is asked
    /// whether its base names a library type.
    static func memberChain(links: Int) -> [MemberAccessExprSyntax] {
        final class Collector: SourceAccurateSyntaxVisitor {
            var members: [MemberAccessExprSyntax] = []

            override func visit(_ node: MemberAccessExprSyntax) -> SyntaxVisitorContinueKind {
                members.append(node)
                return .visitChildren
            }
        }
        let collector = Collector()
        collector.walk(Parser.parse(source: "_ = Node" + String(repeating: ".current", count: links)))
        return collector.members
    }

    /// How many times as much classifying every node of `long` costs as every node of `short`, each
    /// at its best of a hundred brief timings.
    ///
    /// The two take turns. Timed one after the other, a busy spell can cover every timing of one and
    /// none of the other, and on a loaded machine a linear chain then scored as high as 16.
    static func costRatio<Node>(
        of long: [Node],
        to short: [Node],
        classify: (Node) -> NondeterminismSource?
    ) -> Double {
        func time(_ nodes: [Node]) -> Duration {
            let start = ContinuousClock.now
            for node in nodes { _ = classify(node) }
            return ContinuousClock.now - start
        }
        let rounds = (0..<100).map { _ in (long: time(long), short: time(short)) }
        let longBest = rounds.map(\.long).min() ?? .zero
        let shortBest = rounds.map(\.short).min() ?? .zero
        return longBest / shortBest
    }

    /// Four times the links should cost about four times as much: linear scores ~4, and locating
    /// every call scores ~16. The chain stays at 400 links because past ~600 a debug build's
    /// `SyntaxVisitor` walk overflows the stack of the thread a test runs on.
    @Test("a chain four times as long costs about four times as much to classify")
    func chainClassifiesInLinearTime() {
        let short = Self.chainCalls(links: 100)
        let long = Self.chainCalls(links: 400)
        #expect(long.count == 400)
        #expect(long.allSatisfy { NondeterminismSources.source(of: $0) == nil })

        let ratio = Self.costRatio(of: long, to: short, classify: NondeterminismSources.source(of:))
        #expect(
            ratio < 8,
            """
            classifying 4× the links cost \(ratio)× as much. At ~16 every call is being located \
            whether or not it is a source — see NondeterminismSources.source(of:).
            """
        )
    }

    /// A base is looked at, never walked: reading a type's whole path at every link costs the
    /// chain's length each time.
    @Test("a member chain four times as long costs about four times as much to classify")
    func memberChainClassifiesInLinearTime() {
        let short = Self.memberChain(links: 100)
        let long = Self.memberChain(links: 400)
        #expect(long.count == 400)
        #expect(long.allSatisfy { NondeterminismSources.source(of: $0) == nil })

        let ratio = Self.costRatio(of: long, to: short, classify: NondeterminismSources.source(of:))
        #expect(
            ratio < 8,
            """
            classifying 4× the links cost \(ratio)× as much. At ~16 every base is being walked to \
            its bottom — see LibraryName.named(by:).
            """
        )
    }
}
