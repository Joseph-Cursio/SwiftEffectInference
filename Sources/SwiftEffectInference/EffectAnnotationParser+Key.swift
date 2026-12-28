import SwiftSyntax

// MARK: - The key of an externally idempotent effect

extension EffectAnnotationParser {

    /// Extracts the `by:` labelled string-literal argument from an attribute,
    /// if present. Empty-string arguments normalise to nil so
    /// `@ExternallyIdempotent(by: "")` behaves identically to the
    /// label-omitting `@ExternallyIdempotent` form.
    static func extractByLabel(from attr: AttributeSyntax) -> String? {
        guard case .argumentList(let args) = attr.arguments else { return nil }
        for arg in args {
            guard arg.label?.text == "by",
                  let strLit = arg.expression.as(StringLiteralExprSyntax.self),
                  strLit.segments.count == 1,
                  let segment = strLit.segments.first?.as(StringSegmentSyntax.self) else {
                continue
            }
            let text = segment.content.text
            return text.isEmpty ? nil : text
        }
        return nil
    }

    /// Extracts a `(by: paramName)` qualifier if present. Tolerates whitespace
    /// variants. Returns `nil` when the qualifier is absent or malformed.
    ///
    /// The name can also be in quotes, `(by: "paramName")`, as the attribute form
    /// needs it. It is then read as `extractByLabel(from:)` reads it, everything
    /// up to the closing quote, so that one key in both forms is the same key.
    /// A quote that is followed by more text closes nothing, and names no key.
    static func extractByQualifier(from text: Substring) -> String? {
        guard text.first == "(" else { return nil }
        let inside = text.dropFirst().trimmingLeadingWhitespace()
        guard inside.hasPrefix("by:") else { return nil }
        let afterBy = inside.dropFirst(3).trimmingLeadingWhitespace()
        if afterBy.first == "\"" {
            let quoted = afterBy.dropFirst()
            // A block comment comes in one piece, so the line can end before the quote does.
            let key = quoted.prefix { $0 != "\"" && !$0.isNewline }
            guard !key.isEmpty, quoted[key.endIndex...].first == "\"" else { return nil }
            let rest = quoted[key.endIndex...].dropFirst().trimmingLeadingWhitespace()
            return rest.first == ")" || rest.first == "," ? String(key) : nil
        }
        let ident = afterBy.firstIdentifier()
        return ident.isEmpty ? nil : String(ident)
    }
}
