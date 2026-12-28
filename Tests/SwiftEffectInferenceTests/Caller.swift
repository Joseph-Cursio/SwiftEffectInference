import SwiftEffectInference
import SwiftParser

/// A function `go` whose body is the call to test.
enum Caller {
    static let safe = "/// @lint.effect idempotent\n"
    static let unsafe = "/// @lint.effect non_idempotent\n"
    static let exact = "func run(action: () -> Void)"
    static let defaulted = "func run(later: Bool = false, action: () -> Void)"

    /// The effect that `go`'s body gives it, with every function in one file.
    static func effect(ofCalling call: String, _ functions: [String], multiHop: Bool) -> Effect? {
        inference(ofCalling: call, functions, multiHop: multiHop)?.effect
    }

    static func inference(ofCalling call: String, _ functions: [String], multiHop: Bool) -> BodyInference? {
        let source = Parser.parse(source: (functions + [
            Self.unsafe + "func charge() {}", Self.safe + "func ok() {}", "func go() { \(call) }",
        ]).joined(separator: "\n"))
        var table = EffectSymbolTable.build(from: source)
        table.applyBodyInference(to: [source], multiHop: multiHop) { _ in nil }
        return table.upwardInference(for: FunctionSignature(name: "go", argumentLabels: []))
    }
}
