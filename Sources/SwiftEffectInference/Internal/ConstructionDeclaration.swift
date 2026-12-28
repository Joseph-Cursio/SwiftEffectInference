import SwiftSyntax

/// A stored property's declared type, with the declaration it belongs to — so two declarations of
/// one qualified name (`#if` branches, several targets) keep their own.
struct MemberType: Sendable, Equatable {
    let declaration: Syntax
    let type: TypeSyntax
}

/// A `typealias` of a type spelling, with where it is declared — so that a name resolves to the
/// alias Swift would pick there, and not to whichever namesake was collected first.
struct AliasDeclaration: Sendable, Equatable {
    /// The qualified name of the type the alias is a member of, as `enclosingTypeChain(of:)` spells
    /// it, with `.<local>` appended inside a function body; empty at the top level.
    let scope: String
    /// `typealias A = B.C` → `["B", "C"]`.
    let target: [String]
    /// The target as written — where its own names resolve.
    let site: Syntax
}

/// What kind of type a declaration is, as far as constructing it goes.
enum ConstructionKind: Sendable, Equatable {
    case structure
    case classOrActor
    case enumeration
}

/// A defaulted initializer parameter whose default refutes — incurred only by the calls that
/// omit it.
struct OmittedDefault: Sendable, Equatable {
    /// The external label, `_` when there is none.
    let label: String
    /// For an unlabelled parameter, which unlabelled parameter it is: a call that writes more
    /// unlabelled arguments than that supplied it.
    let unlabelledPosition: Int?
    let refutation: PurityRefutation
}

/// One initializer a call may reach, with what reaching it runs.
struct ConstructionInitializer: Sendable, Equatable {
    enum Origin: Sendable, Equatable {
        /// Written in the type or one of its extensions.
        case declared
        /// A struct's synthesized memberwise initializer.
        case memberwise
        /// A root class's implicit `init()`.
        case implicit
        /// Written in an extension of a protocol the type conforms to.
        case protocolExtension
    }

    let parameters: [DeclarationShape.Parameter]
    /// `init(title:)` as a reader would write it.
    let display: String
    let origin: Origin
    let isConvenience: Bool
    /// The body refutes — every call this initializer accepts. A delegating body refutes when the
    /// initializer it delegates to does.
    var bodyRefutation: PurityRefutation?
    /// The struct `var` defaults this initializer runs. Every initializer but the memberwise one
    /// and the delegating ones runs them before its body.
    var storedDefaultRefutation: PurityRefutation?
    var omittedDefaultRefutations: [OmittedDefault]

    /// What a call with `call`'s arguments incurs here.
    func refutation(for call: CallShape) -> PurityRefutation? {
        if let bodyRefutation { return bodyRefutation }
        if let storedDefaultRefutation { return storedDefaultRefutation }
        let written = Set(call.labels)
        let unlabelledWritten = call.ordinary.filter { $0 == "_" }.count
        for omitted in omittedDefaultRefutations {
            if let position = omitted.unlabelledPosition {
                if unlabelledWritten <= position { return omitted.refutation }
            } else if !written.contains(omitted.label) {
                return omitted.refutation
            }
        }
        return nil
    }

    /// Anything a call reaching it can incur.
    var anyRefutation: PurityRefutation? {
        bodyRefutation ?? storedDefaultRefutation ?? omittedDefaultRefutations.first?.refutation
    }

    /// What it runs called as a function value, which evaluates no default argument — except
    /// that a memberwise initializer whose every parameter has a default is also `init()`.
    func referenceRefutation(labels: [String]?) -> PurityRefutation? {
        if let bodyRefutation { return bodyRefutation }
        if let storedDefaultRefutation { return storedDefaultRefutation }
        if origin == .memberwise, labels?.isEmpty ?? true, parameters.allSatisfy(\.isOmittable) {
            return omittedDefaultRefutations.first?.refutation
        }
        return nil
    }
}

/// The arguments a call writes, split the way Swift binds them.
struct CallShape: Hashable {
    /// The labels of the parenthesized arguments, `_` for an unlabelled one.
    let ordinary: [String]
    /// The trailing closures: `_` for the first, then the labels of any more.
    let trailing: [String]

    static let empty = Self(ordinary: [], trailing: [])

    init(ordinary: [String], trailing: [String]) {
        self.ordinary = ordinary
        self.trailing = trailing
    }

    init(_ callSite: CallSiteShape) {
        ordinary = callSite.signature.argumentLabels.dropLast(callSite.trailingClosureCount)
        trailing = callSite.signature.argumentLabels.suffix(callSite.trailingClosureCount)
    }

    /// Built from the arguments alone, so the callee's spelling — `T<G>(…)`, `Outer.T(…)` — never
    /// costs the shape.
    init(_ call: FunctionCallExprSyntax) {
        ordinary = call.arguments.map { $0.label?.unquotedName ?? "_" }
        var closureLabels: [String] = []
        if call.trailingClosure != nil {
            closureLabels.append("_")
            closureLabels += call.additionalTrailingClosures.map(\.label.unquotedName)
        }
        trailing = closureLabels
    }

    /// Every label written, for deciding which defaults the call omitted.
    var labels: [String] { ordinary + trailing }

    /// Whether this call could have reached an initializer or function with `parameters`.
    ///
    /// The parenthesized arguments match in order, skipping only omittable parameters. The first
    /// trailing closure is matched by forward scan (SE-0286): it may bind to any later parameter
    /// with only omittable ones before it, and any further, labelled ones follow in order. This is
    /// looser than the compiler — it does not know which parameters take a function — and looser
    /// is the safe direction: a call accepted by more initializers refutes if any of them does.
    func reaches(_ parameters: [DeclarationShape.Parameter]) -> Bool {
        guard trailing.isEmpty else { return !closurePositions(in: parameters).isEmpty }
        guard let end = Self.scan(parameters, from: 0, labels: ordinary) else { return false }
        return parameters[end...].allSatisfy(\.isOmittable)
    }

    /// The positions in `parameters` where the first trailing closure could go, with the rest of
    /// the call fitting too.
    func closurePositions(in parameters: [DeclarationShape.Parameter]) -> [Int] {
        guard !trailing.isEmpty,
              let afterOrdinary = Self.scan(parameters, from: 0, labels: ordinary) else { return [] }
        var positions: [Int] = []
        for position in afterOrdinary..<parameters.count {
            if let end = Self.scan(parameters, from: position + 1, labels: Array(trailing.dropFirst())),
               parameters[end...].allSatisfy(\.isOmittable) {
                positions.append(position)
            }
            guard parameters[position].isOmittable else { break }
        }
        return positions
    }

    /// The positions of the parameters that the call gives a value, in a function that it reaches.
    /// - Parameter closure: Where the first trailing closure goes, one of `closurePositions(in:)`.
    func positions(in parameters: [DeclarationShape.Parameter], closure: Int?) -> [Int] {
        var positions: [Int] = []
        func add(_ labels: [String], from start: Int) {
            var next = start
            for label in labels {
                if label == "_", let last = positions.last, last >= start, parameters[last].isVariadic { continue }
                guard let position = parameters[next...].firstIndex(where: { $0.label == label }) else { return }
                positions.append(position)
                next = position + 1
            }
        }
        add(ordinary, from: 0)
        if let closure {
            positions.append(closure)
            add(Array(trailing.dropFirst()), from: closure + 1)
        }
        return positions
    }

    /// Matches `labels` against `parameters` from `start`; the index after the last one matched,
    /// or `nil`.
    private static func scan(
        _ parameters: [DeclarationShape.Parameter],
        from start: Int,
        labels: [String]
    ) -> Int? {
        var declared = start
        var written = 0
        while written < labels.count {
            while declared < parameters.count,
                  parameters[declared].label != labels[written],
                  parameters[declared].isOmittable {
                declared += 1
            }
            guard declared < parameters.count, parameters[declared].label == labels[written] else { return nil }
            written += 1
            if parameters[declared].isVariadic {
                while written < labels.count, labels[written] == "_" { written += 1 }
            }
            declared += 1
        }
        return declared
    }
}

/// One declared type and the facts about constructing it.
struct ConstructionDeclaration: Sendable, Equatable {
    let qualifiedName: String
    let bareName: String
    let kind: ConstructionKind
    /// A class nothing may subclass — `final`, or an actor.
    let isFinal: Bool
    let isPropertyWrapper: Bool
    /// The declaration itself, so its inheritance clause resolves from where it is written.
    let site: Syntax
    /// Every type named in an inheritance clause, its own and its extensions', with protocol
    /// compositions spelled out.
    var inheritedNames: [String]
    /// Refutes every construction, whatever initializer it reaches.
    var unconditional: PurityRefutation?
    /// The struct `var` defaults — conditional, because the memberwise initializer takes them as
    /// arguments.
    var conditionalStoredDefault: PurityRefutation?
    var initializers: [ConstructionInitializer]

    /// The witness for constructing it, reaching `cause` through `step`.
    func refuted(via step: PurityRefutation.ConstructionStep, _ cause: PurityRefutation) -> PurityRefutation {
        .refutingConstruction(type: qualifiedName, via: step, cause: cause)
    }

    /// A class that declares no designated initializer of its own inherits its superclass's.
    var inheritsDesignatedInitializers: Bool {
        kind == .classOrActor && !initializers.contains { $0.origin == .declared && !$0.isConvenience }
    }

    /// The initializers `call` fits. Swift prefers a type's own initializer to a protocol
    /// extension's with the same labels, so that one is set aside.
    func accepting(_ call: CallShape) -> [ConstructionInitializer] {
        let fitting = initializers.filter { call.reaches($0.parameters) }
        // The shape guess asks this of every type: with nothing to set aside, build no set.
        guard fitting.contains(where: { $0.origin == .protocolExtension }) else { return fitting }
        let own = fitting.filter { $0.origin != .protocolExtension }
        let ownLabels = Set(own.map { $0.parameters.map(\.label) })
        return own + fitting.filter {
            $0.origin == .protocolExtension && !ownLabels.contains($0.parameters.map(\.label))
        }
    }

    /// Anything any construction path can run — the answer when the path is unknown.
    var anyRefutation: PurityRefutation? {
        unconditional ?? conditionalStoredDefault ?? initializers.lazy.compactMap(\.anyRefutation).first
    }

    /// How many places a refutation can land — what bounds the fixpoint.
    var slotCount: Int {
        2 + initializers.reduce(0) { $0 + 2 + $1.omittedDefaultRefutations.count }
    }

    /// How many of them have one.
    var refutedSlotCount: Int {
        [unconditional, conditionalStoredDefault].compactMap(\.self).count
            + initializers.reduce(0) {
                $0 + [$1.bodyRefutation, $1.storedDefaultRefutation].compactMap(\.self).count
                    + $1.omittedDefaultRefutations.count
            }
    }

    /// `self`, keeping every witness `earlier` already found — so a witness, once assigned, never
    /// changes, and a recursive construction converges instead of nesting one level deeper on
    /// every pass.
    func keeping(_ earlier: Self) -> Self {
        var merged = self
        merged.unconditional = earlier.unconditional ?? unconditional
        merged.conditionalStoredDefault = earlier.conditionalStoredDefault ?? conditionalStoredDefault
        for index in merged.initializers.indices where index < earlier.initializers.count {
            let old = earlier.initializers[index]
            merged.initializers[index].bodyRefutation = old.bodyRefutation ?? merged.initializers[index].bodyRefutation
            merged.initializers[index].storedDefaultRefutation =
                old.storedDefaultRefutation ?? merged.initializers[index].storedDefaultRefutation
            let kept = Dictionary(old.omittedDefaultRefutations.map { ($0.label, $0) }) { first, _ in first }
            merged.initializers[index].omittedDefaultRefutations =
                merged.initializers[index].omittedDefaultRefutations.map { kept[$0.label] ?? $0 }
        }
        return merged
    }
}

extension DeclarationShape {
    /// The shape of an initializer, named `init`.
    static func from(declaration: InitializerDeclSyntax) -> DeclarationShape {
        DeclarationShape(
            name: "init",
            parameters: declaration.signature.parameterClause.parameters.map { param in
                Parameter(
                    label: param.firstName.unquotedName.isEmpty ? "_" : param.firstName.unquotedName,
                    hasDefault: param.defaultValue != nil,
                    isVariadic: param.ellipsis != nil
                )
            }
        )
    }
}
