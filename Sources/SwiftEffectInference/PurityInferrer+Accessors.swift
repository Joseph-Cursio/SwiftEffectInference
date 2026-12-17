import SwiftSyntax

public extension PurityInferrer {

    /// Whether a **computed property's getter** is referentially transparent.
    ///
    /// Callers need this to answer a question the function and closure forms cannot: *is reading
    /// `self.totalChunks` an impurity?* A consumer that only knows about stored properties must
    /// answer "yes, possibly" for every computed one — a computed `var` can read anything at all —
    /// and that answer is far too coarse. `var totalChunks: Int { (byteCount + chunkSize - 1) /
    /// chunkSize }` reads two `let`s and is exactly as pure as they are. Refusing it made the linter
    /// refuse the very value type it had just told a reader to extract.
    ///
    /// **This answers only the effect question — markers and totality — and deliberately not the
    /// state question.** Whether the names the getter reads are themselves immutable is a fact about
    /// the enclosing type, which this leaf cannot see; the caller resolves that. The division matters
    /// for soundness in one specific way: `var now: Date { Date() }` reads no mutable *state* at all,
    /// so a caller checking only names would wave it through. It is the **marker** scan here that
    /// refutes it.
    ///
    /// A setter, `willSet` or `didSet` refutes outright: a property with one is either observed
    /// stored state or a two-way channel, and neither is a value derived from `self`.
    func isPure(_ accessor: AccessorBlockSyntax) -> Bool {
        refutation(for: accessor) == nil
    }

    /// **Why** `accessor`'s getter is not a derived value, or `nil` when it is.
    ///
    /// `isPure(_ accessor:)` is defined as *this returned nothing*. `.notAGetter`
    /// names the specifier that disqualified the property, which is a different
    /// piece of advice from every other case here: a `didSet` is not a bug to fix,
    /// it is a statement that the property is observed stored state.
    ///
    /// A getter that declares `async` or `throws` is refuted outright, as a closure
    /// is: there is no `.pureButPartial` for a getter. Swift never infers either for
    /// one, so unlike a closure's, its body isn't searched for them.
    func refutation(for accessor: AccessorBlockSyntax) -> PurityRefutation? {
        switch accessor.accessors {
        case .getter(let statements):
            // The shorthand `var x: Int { … }` — the body IS the getter.
            return bodyRefutation(Syntax(statements))

        case .accessors(let list):
            var getterBody: Syntax?
            for declaration in list {
                switch declaration.accessorSpecifier.tokenKind {
                case .keyword(.get):
                    guard let body = declaration.body else { return .noBody }
                    if let effects = declaration.effectSpecifiers {
                        if effects.asyncSpecifier != nil { return .declaredAsync }
                        if effects.throwsClause != nil { return .declaredThrows }
                    }
                    getterBody = Syntax(body.statements)

                default:
                    // `set`, `willSet`, `didSet`, `_modify`, … — not a derived value.
                    return .notAGetter(declaration.accessorSpecifier.text)
                }
            }
            guard let getterBody else { return .noBody }
            return bodyRefutation(getterBody)
        }
    }
}
