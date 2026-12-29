import SwiftSyntax

/// The name of the library type or function an expression spells, however it is written: `Locale` for
/// `Locale`, `Foundation.Locale`, `Locale.self` and `` `Locale` ``.
///
/// One answer for every check that looks for a library name, so that none of them reads
/// `ContinuousClock()` and misses `Swift.ContinuousClock()`. Behind a base that is not one of its
/// modules a name is another declaration that only shares it: `Other.Locale`, `host.gettimeofday`.
///
/// **Not seen:** a name behind another framework that hands Foundation on. `SwiftUI.Date()` compiles,
/// and so does the same behind any module that re-exports Foundation, which is no list to write down.
///
/// Every call of every body is asked, so this looks at a fixed number of nodes and never walks down a
/// chain. `ConstructionChecker.typeComponents(of:)` does, so asking it at every link of `a.b.c…` would
/// cost the square of the chain's length.
enum LibraryName {

    /// The modules each name is accepted behind: the one that declares it, and the ones that hand it
    /// on, as `Foundation` does Dispatch and the C library. Built from the sets the checks match
    /// against, so a name added to one of those is accepted behind its modules too.
    private static let modules: [String: Set<String>] = {
        let concurrency: Set = ["Swift", "_Concurrency"]
        let foundation: Set = ["Foundation", "FoundationEssentials"]
        let coreFoundation: Set = ["CoreFoundation", "Foundation"]
        let dispatch: Set = ["Dispatch", "CoreFoundation", "Foundation"]
        let cLibrary = dispatch.union(["Darwin", "Glibc", "Musl", "Android", "Bionic", "WASILibc"])
        let groups: [(names: Set<String>, modules: Set<String>)] = [
            (NondeterminismSources.ambientClockTypes.union(["Task"]), concurrency),
            (NondeterminismSources.ambientEnvironmentTypes.union(["Date", "UUID"]), foundation),
            (PurityInferrer.ambientCurrentTypes.union(PurityInferrer.freshConstructions), foundation),
            (MarkerUses.foundationTypes, foundation),
            (MarkerUses.standardTypes.union(MarkerUses.standardFunctions), ["Swift"]),
            (MarkerUses.loggerTypes, ["os", "OSLog", "Logging"]),
            (["CFAbsoluteTimeGetCurrent"], coreFoundation),
            (["DispatchTime", "DispatchWallTime"], dispatch),
            (NondeterminismSources.monotonicClockFunctions.union(NondeterminismSources.randomFunctions), cLibrary),
            (MarkerUses.cFunctions, cLibrary),
        ]
        return groups.reduce(into: [:]) { table, group in
            for name in group.names { table[name] = group.modules }
        }
    }()

    /// The name `expression` spells: any bare name, or one of the table's behind one of its modules.
    /// A trailing `.self` and generic arguments (`Task<Never, Never>`) are the same type.
    static func named(by expression: ExprSyntax) -> String? {
        let written = dropping(.`self`, from: expression)
        let type = written.as(GenericSpecializationExprSyntax.self)?.expression ?? written
        if let reference = type.as(DeclReferenceExprSyntax.self) { return reference.baseName.unquotedName }
        guard let member = type.as(MemberAccessExprSyntax.self),
              let module = member.base?.as(DeclReferenceExprSyntax.self)?.baseName.unquotedName else { return nil }
        let name = member.declName.baseName.unquotedName
        return modules[name]?.contains(module) == true ? name : nil
    }

    /// The name of the function `callee` calls or the type it constructs: `named(by:)`, with or
    /// without the initializer written out, as in `ContinuousClock.init`.
    static func called(by callee: ExprSyntax) -> String? {
        named(by: dropping(.`init`, from: callee))
    }

    /// `expression` without a last `.init` or `.self`. In backticks either is a member that has the
    /// name, not the keyword, and stays.
    private static func dropping(_ keyword: Keyword, from expression: ExprSyntax) -> ExprSyntax {
        guard let member = expression.as(MemberAccessExprSyntax.self), let base = member.base,
              member.declName.baseName.tokenKind == .keyword(keyword) else { return expression }
        return base
    }
}
