import SwiftSyntax

// MARK: - Receiver shapes and name lexicon

extension CallSiteEffectInferrer {

    /// Whether one of the words that `name` is made of is in `words`, which are lowercase. The
    /// logger, metric and codec rules share this.
    ///
    /// A whole word counts wherever it stands, so `requestLogger` and `logHandler` are loggers. Part of
    /// a word doesn't: `dialog` isn't a logger, nor is `parameter` a meter. What the word means can't be
    /// told, so `logInForm` still counts.
    static func isReceiver(_ name: String, namedByAnyOf words: Set<String>) -> Bool {
        self.words(in: name).contains { words.contains($0) }
    }

    /// The words of an identifier, in lowercase: `os_log` is "os" and "log", `requestLogger2` is
    /// "request" and "logger", and `HTTPLogHandler` is "http", "log" and "handler".
    static func words(in name: String) -> [String] {
        var words: [String] = []
        var word = ""
        var previous: Character?
        let characters = Array(name)
        for (index, character) in characters.enumerated() {
            let next = index + 1 < characters.count ? characters[index + 1] : nil
            // A capital starts a word, unless it follows another. Then it does only if a lowercase
            // letter comes next: the L of `OSLog`.
            let startsWord = character.isUppercase
                && (previous?.isUppercase != true || next?.isLowercase == true)
            if startsWord || !character.isLetter, !word.isEmpty {
                words.append(word)
                word = ""
            }
            if character.isLetter { word += character.lowercased() }
            previous = character
        }
        return word.isEmpty ? words : words + [word]
    }

    /// `logger`, `Log`, `os_log`, `requestLogger` and the like. `oslog` and `syslog` are the system's
    /// own loggers, written as one word. Any other compound in lowercase, such as `applog`, looks the
    /// same as `catalog`, and is missed.
    static func isLoggerReceiver(_ name: String) -> Bool {
        isReceiver(name, namedByAnyOf: loggerWords)
    }

    private static let loggerWords: Set<String> = ["log", "logger", "logging", "oslog", "syslog"]

    /// The logger that `call` is made on, as a reason names it, or `nil` if its receiver, whose name is
    /// `name`, doesn't look like one.
    ///
    /// Categories are often members of a logger's type: `Logger.login.error("x")`, or `Log.shared`. So
    /// a lowercase member counts if the last word of its type's name is a logger's. A value's member,
    /// as in `logger.store.info("x")`, is something else, and so is a nested type's: `Logger.Level.info`
    /// is a value.
    static func loggerReceiver(of call: FunctionCallExprSyntax, named name: String) -> String? {
        if isLoggerReceiver(name) { return name }
        guard name.first(where: \.isLetter)?.isLowercase == true,
              let base = call.calledExpression.as(MemberAccessExprSyntax.self)?.base,
              let type = unwrapped(base).as(MemberAccessExprSyntax.self)?.base?.referenceBaseName,
              type.first(where: \.isLetter)?.isUppercase == true,
              let last = words(in: type).last, loggerWords.contains(last) else { return nil }
        return "\(type).\(name)"
    }

    /// Matches swift-metrics primitive receivers and conventional siblings.
    /// `counter`, `Counter`, `gauge`, `meter`, `timer`, `recorder`, plus
    /// longer names with one of these words (`activeRequestMeter`, `requestCounter`, etc.).
    /// Round-12 follow-on — observationally absorbs metric mutations the
    /// same way the logger path absorbs log emissions.
    static func isMetricReceiver(_ name: String) -> Bool {
        isReceiver(name, namedByAnyOf: ["counter", "gauge", "meter", "timer", "recorder"])
    }

    static let metricObservationMethods: Set<String> = [
        "increment", "decrement",
        "record", "recordNanoseconds",
        "observe",
        "startTimer",
    ]

    /// Matches Foundation/SwiftNIO codec receivers. Conservative: one of the
    /// name's words must be `decoder` or `encoder`, in any case. Silences codec instances like
    /// `decoder.decode(...)` without needing a full type resolver.
    static func isCodecReceiver(_ name: String) -> Bool {
        isReceiver(name, namedByAnyOf: ["decoder", "encoder"])
    }

    static let codecMethods: Set<String> = [
        "decode", "encode"
    ]

    static let loggerLevelMethods: Set<String> = [
        "trace", "debug", "info", "notice",
        "warning", "error", "critical", "fault",
        "log",
    ]

    static let nonIdempotentNames: Set<String> = [
        "create",
        "insert",
        "append",
        "publish",
        "enqueue",
        "post",
        "send",
        "stop",
        "destroy",
        "update",
        // Server-app verbs — added from the isowords round (slot 13).
        // `startDailyChallenge` was a real `INSERT` without `ON CONFLICT`
        // that the prior lexicon missed on the default `replayable` tier.
        "submit",
        "start",
        "complete",
        "register",
    ]

    static let idempotentNames: Set<String> = [
        "upsert",
        "setIfAbsent",
        "replace",
    ]

    /// Returns the matched prefix when `name` is a non-idempotent
    /// camelCase-composed name (e.g. `sendEmail`, `createUser`,
    /// `publishEvent`). Returns `nil` when:
    /// - `name` exactly equals a whitelist entry (handled by bare-name path)
    /// - `name` starts with a whitelist entry but the next character is
    ///   lowercase (e.g. `sending`, `sender`, `publisher`, `appending`,
    ///   `creator`) — typically participle or noun forms, not mutation verbs
    /// - `name` doesn't start with any whitelist entry
    /// - the entry isn't a verb in `name`, as in `startLocation`: see `isVerb(_:in:)`
    ///
    /// The camel-case gate is the key precision mechanism. Swift methods
    /// almost always camelCase, so `prefix + Uppercase` signals a composed
    /// verb ("send-email", "create-user") while `prefix + lowercase`
    /// signals a continuation of the prefix into a different word
    /// ("send-ing", "publish-er").
    static func matchesNonIdempotentPrefix(_ name: String) -> String? {
        for prefix in nonIdempotentNames {
            guard name.hasPrefix(prefix), name.count > prefix.count else { continue }
            let nextIndex = name.index(name.startIndex, offsetBy: prefix.count)
            if name[nextIndex].isUppercase { return isVerb(prefix, in: name) ? prefix : nil }
        }
        return nil
    }

    /// Whether `prefix`, which `name` begins with, is the verb that the guess takes it for. It isn't in:
    /// - `startOfDay`, or any name that goes on with "of", since none of the verbs does;
    /// - `startLocation`, where the start is a place or a time. The noun has to end the name, or go on
    ///   with "of" or "for", as in `startIndexOfLastWord`. In `startLocationUpdates`, the updates are
    ///   what is started;
    /// - `postProcess` and `postDominates`, where "post" means "after". They may well change something,
    ///   but the name doesn't say so. `postOrderBlocks` is missed, since an order can be posted;
    /// - `submitLabel` and `submitScope`, which are SwiftUI's view modifiers.
    ///
    /// There is no general rule for nouns, because the same shape is often an action: an encoder's
    /// `startValue()` writes something.
    private static func isVerb(_ prefix: String, in name: String) -> Bool {
        let rest = Array(words(in: name).dropFirst())
        guard let next = rest.first, next != "of" else { return false }
        switch prefix {
        case "start":
            let isWholeNoun = rest.count == 1 || rest[1] == "of" || rest[1] == "for"
            return !(placesAndTimes.contains(next) && isWholeNoun)

        case "post":
            return !["process", "processing", "dominates"].contains(next)

        case "submit":
            return rest != ["label"] && rest != ["scope"]

        default:
            return true
        }
    }

    /// What `start` can be the start of, in one word.
    private static let placesAndTimes: Set<String> = [
        "location", "position", "index", "offset", "line", "column", "slot",
        "point", "pointer", "address", "coordinate", "angle", "radius",
        "time", "timestamp", "date",
    ]
}
