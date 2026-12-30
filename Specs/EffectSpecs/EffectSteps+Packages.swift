import Gherkin

/// The steps for what a tool does with a whole package: purity judged with every file, and effects followed with no
/// time left or without guessing. The other steps that follow effects are in EffectSteps+Bodies.swift.
extension EffectSteps {
    static func definePackageSteps(in registry: inout StepRegistry<EffectWorld>) throws {
        try registry.define("construction facts are built from every file") { world, _ in
            try world.buildConstructionFactsFromEveryFile()
        }
        try registry.define("the purity of every function in every file is inferred") { world, _ in
            try world.inferPurityInEveryFile()
        }
        try registry.define("effects are followed from function to function, with no time left") { world, _ in
            try world.inferBodies(following: true, budget: .zero)
        }
        try registry.define("effects are followed from function to function, without guessing") { world, _ in
            try world.inferBodies(following: true, guessing: false)
        }
    }
}
