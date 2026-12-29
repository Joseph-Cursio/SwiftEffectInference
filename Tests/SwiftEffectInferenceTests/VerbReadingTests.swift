@testable import SwiftEffectInference
import SwiftParser
import SwiftSyntax
import Testing

/// Which names that begin with one of the fourteen verbs do say that something is done.
@Suite("Names that begin like a verb")
struct VerbReadingTests {

    private static func guess(_ name: String) throws -> Effect? {
        let item = try #require(Parser.parse(source: "store.\(name)(value)").statements.first?.item)
        return CallSiteEffectInferrer.infer(call: try #require(item.as(FunctionCallExprSyntax.self)))
    }

    @Test("a start that is a place or a time is not an action", arguments: [
        "startLocation", "startIndex", "startPosition", "startOffset", "startLine", "startColumn", "startSlot",
        "startPoint", "startPointer", "startAddress", "startCoordinate", "startAngle", "startRadius", "startTime",
        "startTimestamp", "startDate",
        "startIndexOfLastWord", "startDateForRule", "startOfDay", "startOfTheFirstLine",
    ])
    func placeOrTime(name: String) throws {
        #expect(try Self.guess(name) == nil)
    }

    /// The words after the place or time are what is started.
    @Test("a longer name that starts something is an action", arguments: [
        "startLocationUpdates", "startLocationUpdatesForUser", "startIndexBuild", "startTimeTracking",
        "startLineAnimation", "startTimer", "startIndexing", "startPointerCapture", "startNewLine",
        "startNextSlot", "startSpan", "startDailyChallenge", "startOffscreenRender", "startListening",
        "startValue", "startKey",
    ])
    func startsSomething(name: String) throws {
        #expect(try Self.guess(name) == .nonIdempotent)
    }

    @Test("only start has a place or a time", arguments: [
        "createIndex", "updateLocation", "insertLine", "appendPoint", "sendDate", "postLocation", "stopTime",
        "registerSlot",
    ])
    func otherVerbs(name: String) throws {
        #expect(try Self.guess(name) == .nonIdempotent)
    }

    @Test("post can mean after", arguments: [
        "postProcess", "postProcessTokens", "postProcessing", "postDominates",
    ])
    func postMeaningAfter(name: String) throws {
        #expect(try Self.guess(name) == nil)
    }

    @Test("post is an action otherwise", arguments: [
        "postStatus", "postOrder", "postProcessorEvent", "postMessage", "postNotification",
        // Only after "post".
        "startProcess", "startProcessing", "createProcess",
    ])
    func postMeaningSend(name: String) throws {
        #expect(try Self.guess(name) == .nonIdempotent)
    }

    @Test("submit is no action in the names of SwiftUI's modifiers", arguments: [
        ("submitLabel", nil), ("submitScope", nil),
        ("submitLabelChange", Effect.nonIdempotent), ("submitForm", .nonIdempotent),
        ("createLabel", .nonIdempotent), ("updateScope", .nonIdempotent),
    ])
    func submitModifiers(name: String, expected: Effect?) throws {
        #expect(try Self.guess(name) == expected)
    }

    @Test("no verb takes `of`, unless `of` only begins its word", arguments: [
        ("appendOfStructProperty", nil), ("updateOfName", nil),
        ("createOffer", Effect.nonIdempotent), ("sendOffset", .nonIdempotent), ("startOffice", .nonIdempotent),
    ])
    func followedByOf(name: String, expected: Effect?) throws {
        #expect(try Self.guess(name) == expected)
    }
}
