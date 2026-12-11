import Gherkin
import GherkinTesting
import Testing

/// Runs every scenario in Specs/Features against SwiftEffectInference, each as a test case of its own.
struct FeatureSpecs {
    /// A file that doesn't parse would otherwise run none of its scenarios, and read as passing.
    @Test
    func everyFeatureFileParses() {
        FeatureFiles.shared.recordErrors()
    }

    /// One scenario. A `@wip` one is expected not to pass yet, and fails once it does, so the tag comes off.
    @Test(arguments: FeatureFiles.shared.scenarios)
    func scenario(_ scenario: FeatureScenario) async throws {
        let runner = ScenarioRunner(registry: try EffectSteps.registry()) { EffectWorld() }
        scenario.record(
            await runner.run(scenario.pickle),
            addStepsTo: "Specs/EffectSpecs/EffectSteps.swift, and the phrase to Specs/STEPS.md"
        )
    }
}
