import Gherkin
import SwiftEffectInference

/// What a scenario finds about the captures its closures write to.
extension EffectWorld {
    /// What `PurityInferrer` says about the captured writes of one closure.
    struct CapturedWrite {
        /// The name of the constant the closure helps define.
        let closure: String
        /// `mutatedCaptureName(_:)`, or nil when it finds no write.
        let capture: String?
    }

    /// `When captured writes are looked for in every closure`: nested ones included, in the order of the file.
    func findCapturedWrites() throws {
        capturedWrites = try Self.closures(in: requireFile()).map { closure in
            CapturedWrite(
                closure: try Self.name(of: closure),
                capture: PurityInferrer().mutatedCaptureName(closure)
            )
        }
    }

    func requireCapturedWrites() throws -> [CapturedWrite] {
        guard let capturedWrites else {
            throw StepFailure("No captured writes were looked for yet: a When step comes before this.")
        }
        return capturedWrites
    }
}

/// The steps of `purity/captured-writes.feature`.
extension EffectSteps {
    static func defineCapturedWriteSteps(in registry: inout StepRegistry<EffectWorld>) throws {
        try registry.define("captured writes are looked for in every closure") { world, _ in
            try world.findCapturedWrites()
        }
        try registry.define("the captured writes are:") { world, context in
            let writes = try world.requireCapturedWrites()
            let table = try context.dataTable()
            let header = ["closure", "writes to"]
            try expect(table.header == header, "The table's columns are \"closure\" and \"writes to\".")
            let actual = writes.map { [$0.closure, $0.capture ?? ""] }
            try expectEqual(
                rows: actual, Array(table.rows.dropFirst()), what: "The captured writes", header: header
            )
        }
    }
}
