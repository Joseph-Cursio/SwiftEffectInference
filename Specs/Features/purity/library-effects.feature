Feature: Functions that use the system or the user's language by a name the library doesn't know
  A function that saves a file or opens a web page does something each time it runs. One that sorts names by the rules
  of the user's language can give another order on another machine. Neither is pure, and a tool that generates tests
  runs a "pure" function many times.

  PurityInferrer knows such functions by name. markers.feature has the names on its lists. This feature is about
  everyday names that are on none, and about code that only looks like one of them.

  Rule: The same job is caught when it goes through a name on the lists

    Scenario: Saving a file, opening a page, waiting, and using the user's language refute
      Given the Swift file:
        """swift
        func save(_ photo: Data, at path: String) { FileManager.default.createFile(atPath: path, contents: photo) }
        func open(_ page: URL) { NSWorkspace.shared.open(page) }
        func ringLater() { DispatchQueue.main.asyncAfter(deadline: .now() + 60) { ring() } }
        func priceTag(_ price: Double) -> String { price.formatted(.currency(code: "EUR")) }
        func language() -> String { Locale.current.identifier }
        """
      When the purity of every function is inferred
      Then the verdicts are:
        | function  | verdict | reason                                            |
        | save      | refuted | references the side-effect marker `FileManager`   |
        | open      | refuted | references the side-effect marker `NSWorkspace`   |
        | ringLater | refuted | references the side-effect marker `DispatchQueue` |
        | priceTag  | refuted | references the nondeterminism marker `formatted`  |
        | language  | refuted | reads the ambient environment: `Locale.current`   |

  Rule: Harmless code is pure if the word it shares with a system effect is on none of the lists

    A word that is on them refutes harmless code too, as over-cautious.feature shows.

    Scenario: Building text line by line, preparing a request, and asking about a timer or a clipboard
      Given the Swift file:
        """swift
        func receipt(_ lines: [String]) -> String {
            var text = ""
            for line in lines { line.write(to: &text) }
            return text
        }
        func request(_ page: URL) -> URLRequest { URLRequest(url: page, timeoutInterval: 30) }
        func isSet(_ alarm: Timer?) -> Bool { alarm != nil }
        func isShared(_ name: UIPasteboard.Name) -> Bool { name == .general }
        """
      When the purity of every function is inferred
      Then the verdicts are:
        | function | verdict |
        | receipt  | pure    |
        | request  | pure    |
        | isSet    | pure    |
        | isShared | pure    |

    Scenario: Text and an order that don't depend on who runs the program are pure
      The function is given the language, sets it itself, or uses none.

      Given the Swift file:
        """swift
        func sorted(_ guests: [String]) -> [String] { guests.sorted() }
        func isBefore(_ a: String, _ b: String) -> Bool { a.compare(b, options: .caseInsensitive) == .orderedAscending }
        func heading(_ title: String, _ language: Locale) -> String { title.uppercased(with: language) }
        func priceTag(_ price: Double) -> String? {
            let formatter = NumberFormatter()
            formatter.numberStyle = .currency
            formatter.locale = Locale(identifier: "de_DE")
            return formatter.string(from: price as NSNumber)
        }
        """
      When the purity of every function is inferred
      Then the verdicts are:
        | function | verdict |
        | sorted   | pure    |
        | isBefore | pure    |
        | heading  | pure    |
        | priceTag | pure    |

  Rule: Known gaps, where a function that uses the system or the user's language is judged pure and shouldn't be

    A row that starts to pass fails its test. Then move it to the first rule above.

    # Today these are judged pure, as their names are on no list. A tool that runs a pure function with thousands of
    # inputs would overwrite the user's files, replace what they copied, or open a page each time. The two that save
    # hide the error with try?. In a function that throws, a try refutes whatever it calls.
    # https://github.com/Joseph-Cursio/SwiftEffectInference/issues/131
    @wip
    Scenario Outline: <effect> is a side effect
      Given the Swift file:
        """swift
        func f(_ note: String, _ photo: Data, _ file: URL, _ page: URL) { <code> }
        """
      When the purity of every function is inferred
      Then the verdicts are:
        | function | verdict |
        | f        | refuted |

      Examples:
        | effect                   | code                                                                      |
        | Saving text to a file    | try? note.write(to: file, atomically: true, encoding: .utf8)              |
        | Saving data to a file    | let isSaved = (try? photo.write(to: file)) != nil; use(isSaved)           |
        | Copying to the clipboard | UIPasteboard.general.string = note                                        |
        | Copying on a Mac         | NSPasteboard.general.setString(note, forType: .string)                    |
        | Opening a page on iOS    | UIApplication.shared.open(page)                                           |
        | Starting a timer         | Timer.scheduledTimer(withTimeInterval: 60, repeats: true) { _ in ring() } |

    # Today these are judged pure, as their names aren't on the lists that judge a function. Each uses the language or
    # region that the user has set. So a test that expects one answer can pass on its author's machine and fail on a
    # colleague's or a build server.
    # https://github.com/Joseph-Cursio/SwiftEffectInference/issues/122
    @wip
    Scenario Outline: <text> depends on the user's language or region
      Given the Swift file:
        """swift
        func f(_ a: String, _ b: String, _ price: Double, _ bytes: Int64) { use(<code>) }
        """
      When the purity of every function is inferred
      Then the verdicts are:
        | function | verdict |
        | f        | refuted |

      Examples:
        | text                   | code                                               |
        | A translated text      | NSLocalizedString("thanks", comment: "")           |
        | A String(localized:)   | String(localized: "thanks")                        |
        | An order like Finder's | a.localizedStandardCompare(b) == .orderedAscending |
        | A localized uppercase  | a.localizedUppercase                               |
        | A formatted price      | NumberFormatter().string(from: price as NSNumber)  |
        | A formatted file size  | ByteCountFormatter().string(fromByteCount: bytes)  |
        | A list written as text | ListFormatter.localizedString(byJoining: [a, b])   |
