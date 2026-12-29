Feature: What counts as a side effect or as nondeterminism
  PurityInferrer refutes a function that names something with a side effect, or something whose answer the inputs
  don't decide. It reads only the text of the code, so it looks for names. Some refute wherever they are written. Others
  refute only in a certain form, because the same name is also used for something harmless.

  A false "refuted" costs a suggestion. A false "pure" can get a function with side effects run thousands of times by a
  property test. So where a name leaves doubt, it refutes.

  functions.feature says when a function is refuted for other reasons, which reason is given first, and that a name
  counts behind its module, in backticks and in a default value, but not in a string or a comment. It also has the file
  reads that go by contentsOf:, such as String(contentsOf:). Every scenario here asks a PurityInferrer with no
  construction facts.

  Rule: Some names are side effects wherever they are written in a body

    The examples give every name on the list. A name added to the list needs a row here.

    Scenario Outline: <marker> is a side effect
      Given the Swift file:
        """swift
        func f() { <code> }
        """
      When the purity of every function is inferred
      Then the verdicts are:
        | function | verdict | reason                                       |
        | f        | refuted | references the side-effect marker `<marker>` |

      Examples: Printing and logging
        | marker | code               |
        | print  | print("x")         |
        | fputs  | fputs("x", stderr) |
        | NSLog  | NSLog("x")         |
        | os_log | os_log("x")        |

      Examples: Files
        | marker                               | code                                             |
        | FileManager                          | FileManager.default.createFile(atPath: path)     |
        | FileHandle                           | FileHandle.standardError.write(data)             |
        | contentsOfFile                       | _ = try? String(contentsOfFile: path)            |
        | contentsOfDirectory                  | _ = try? files.contentsOfDirectory(atPath: path) |
        | resourceValues                       | _ = try? url.resourceValues(forKeys: [])         |
        | checkResourceIsReachable             | _ = try? url.checkResourceIsReachable()          |
        | checkPromisedItemIsReachable         | _ = try? url.checkPromisedItemIsReachable()      |
        | startAccessingSecurityScopedResource | _ = url.startAccessingSecurityScopedResource()   |
        | stopAccessingSecurityScopedResource  | url.stopAccessingSecurityScopedResource()        |

      Examples: This process
        | marker   | code                            |
        | setenv   | _ = setenv("LEVEL", "debug", 1) |
        | unsetenv | _ = unsetenv("LEVEL")           |
        | usleep   | _ = usleep(500)                 |

      Examples: The network, preferences, queues and other processes
        | marker              | code                                              |
        | URLSession          | URLSession.shared.dataTask(with: url).resume()    |
        | UserDefaults        | UserDefaults.standard.set(1, forKey: "launches")  |
        | NotificationCenter  | NotificationCenter.default.post(name: name)       |
        | DispatchQueue       | DispatchQueue.main.async { }                      |
        | Process             | _ = Process()                                     |
        | Pipe                | _ = Pipe()                                        |
        | posix_spawn         | _ = posix_spawn(&pid, path, nil, nil, argv, nil)  |
        | execv               | _ = execv(path, argv)                             |
        | AuthorizationCreate | _ = AuthorizationCreate(nil, nil, [], &reference) |

      Examples: Other apps, windows, notifications, sounds and scripts
        | marker                               | code                                                    |
        | NSWorkspace                          | NSWorkspace.shared.open(url)                            |
        | NSApp                                | NSApp.activate(ignoringOtherApps: true)                 |
        | activateFileViewerSelecting          | workspace.activateFileViewerSelecting([url])            |
        | urlForApplication                    | _ = workspace.urlForApplication(toOpen: url)            |
        | openURL                              | openURL(url)                                            |
        | LSOpenCFURLRef                       | LSOpenCFURLRef(url, nil)                                |
        | runModal                             | _ = panel.runModal()                                    |
        | UNUserNotificationCenter             | UNUserNotificationCenter.current().add(request)         |
        | NSUserNotificationCenter             | NSUserNotificationCenter.default.deliver(note)          |
        | CFNotificationCenterPostNotification | CFNotificationCenterPostNotification(center, name, nil) |
        | AudioServicesPlaySystemSound         | AudioServicesPlaySystemSound(1_104)                     |
        | NSBeep                               | NSBeep()                                                |
        | NSAppleScript                        | _ = NSAppleScript(source: text)                         |
        | NSUserAppleScriptTask                | _ = try? NSUserAppleScriptTask(url: url)                |
        | NSUserUnixTask                       | _ = try? NSUserUnixTask(url: url)                       |
        | OSAScript                            | _ = OSAScript(source: text)                             |

      Examples: The keychain and SQLite
        | marker              | code                                                   |
        | SecItemAdd          | _ = SecItemAdd(query, nil)                             |
        | SecItemUpdate       | _ = SecItemUpdate(query, changes)                      |
        | SecItemDelete       | _ = SecItemDelete(query)                               |
        | SecItemCopyMatching | _ = SecItemCopyMatching(query, &result)                |
        | sqlite3_open        | _ = sqlite3_open(path, &database)                      |
        | sqlite3_open_v2     | _ = sqlite3_open_v2(path, &database, flags, nil)       |
        | sqlite3_exec        | _ = sqlite3_exec(database, sql, nil, nil, nil)         |
        | sqlite3_prepare_v2  | _ = sqlite3_prepare_v2(database, sql, -1, &query, nil) |
        | sqlite3_step        | _ = sqlite3_step(query)                                |
        | sqlite3_reset       | _ = sqlite3_reset(query)                               |
        | sqlite3_finalize    | _ = sqlite3_finalize(query)                            |
        | sqlite3_bind_text   | _ = sqlite3_bind_text(query, 1, text, -1, nil)         |
        | sqlite3_column_text | _ = sqlite3_column_text(query, 0)                      |
        | sqlite3_errmsg      | _ = sqlite3_errmsg(database)                           |
        | sqlite3_close       | _ = sqlite3_close(database)                            |
        | sqlite3_close_v2    | _ = sqlite3_close_v2(database)                         |

    Scenario: Naming the type is enough, whatever is done with it
      Given the Swift file:
        """swift
        func check(_ value: Any) -> Bool { value is FileManager }
        func none() -> Bool { let handle: FileHandle? = nil; return handle == nil }
        """
      When the purity of every function is inferred
      Then the verdicts are:
        | function | verdict | reason                                          |
        | check    | refuted | references the side-effect marker `FileManager` |
        | none     | refuted | references the side-effect marker `FileHandle`  |

    Scenario: A name that a pure function has a use for isn't on the list
      NSPasteboard, for one, has a nested type for kinds of data, which a pure function can work with. So its side
      effects aren't seen either.

      Given the Swift file:
        """swift
        func isText(_ type: NSPasteboard.PasteboardType) -> Bool { type == NSPasteboard.PasteboardType.string }
        func copy(_ text: String) { NSPasteboard.general.setString(text, forType: .string) }
        """
      When the purity of every function is inferred
      Then the verdicts are:
        | function | verdict |
        | isText   | pure    |
        | copy     | pure    |

  Rule: Some names are nondeterminism wherever they are written in a body

    The examples give every name on the list. A name added to the list needs a row here.

    Scenario Outline: <marker> is nondeterminism
      Given the Swift file:
        """swift
        func f() { <code> }
        """
      When the purity of every function is inferred
      Then the verdicts are:
        | function | verdict | reason                                          |
        | f        | refuted | references the nondeterminism marker `<marker>` |

      Examples: The clock
        | marker                   | code                                 |
        | Date                     | use(Date())                          |
        | CFAbsoluteTimeGetCurrent | use(CFAbsoluteTimeGetCurrent())      |
        | CACurrentMediaTime       | use(CACurrentMediaTime())            |
        | clock_gettime_nsec_np    | use(clock_gettime_nsec_np(clockID))  |
        | timeIntervalSinceNow     | use(due.timeIntervalSinceNow)        |
        | isDateInToday            | use(calendar.isDateInToday(due))     |
        | isDateInYesterday        | use(calendar.isDateInYesterday(due)) |
        | isDateInTomorrow         | use(calendar.isDateInTomorrow(due))  |

      Examples: Random numbers and fresh identifiers
        | marker                      | code                                                 |
        | random                      | use(Int.random(in: 1...6))                           |
        | randomElement               | use(cards.randomElement())                           |
        | shuffled                    | use(cards.shuffled())                                |
        | SystemRandomNumberGenerator | var dice = SystemRandomNumberGenerator(); use(&dice) |
        | sharedRandom                | use(GKRandomSource.sharedRandom().nextInt())         |
        | arc4random                  | use(arc4random())                                    |
        | arc4random_uniform          | use(arc4random_uniform(6))                           |
        | arc4random_buf              | arc4random_buf(&bytes, 16)                           |
        | drand48                     | use(drand48())                                       |
        | getentropy                  | _ = getentropy(&bytes, 16)                           |
        | SecRandomCopyBytes          | _ = SecRandomCopyBytes(nil, 16, &bytes)              |
        | UUID                        | use(UUID())                                          |

      Examples: The user and the user's settings
        | marker                 | code                                       |
        | autoupdatingCurrent    | use(Locale.autoupdatingCurrent.identifier) |
        | NSUserName             | use(NSUserName())                          |
        | NSFullUserName         | use(NSFullUserName())                      |
        | NSHomeDirectory        | use(NSHomeDirectory())                     |
        | NSHomeDirectoryForUser | use(NSHomeDirectoryForUser("sam"))         |
        | NSTemporaryDirectory   | use(NSTemporaryDirectory())                |

      Examples: The environment of the process
        | marker | code                |
        | getenv | use(getenv("HOME")) |

    Scenario: The arguments aren't read, so a call that always gives the same answer refutes too
      Given the Swift file:
        """swift
        func epoch() -> Date { Date(timeIntervalSince1970: 0) }
        func parse(_ text: String) -> UUID? { UUID(uuidString: text) }
        func roll(_ generator: inout Seeded) -> Int { Int.random(in: 1...6, using: &generator) }
        func deal(_ cards: [Int], _ generator: inout Seeded) -> [Int] { cards.shuffled(using: &generator) }
        """
      When the purity of every function is inferred
      Then the verdicts are:
        | function | verdict | reason                                          |
        | epoch    | refuted | references the nondeterminism marker `Date`     |
        | parse    | refuted | references the nondeterminism marker `UUID`     |
        | roll     | refuted | references the nondeterminism marker `random`   |
        | deal     | refuted | references the nondeterminism marker `shuffled` |

  Rule: In a key path, only the names of properties count

    A key path's component is a property, and most names on the lists are types, functions or methods, so there they
    are some other type's property. A key path's root is a type, and what is in its subscript is run.

    Scenario: A component, a root and a subscript
      Given the Swift file:
        """swift
        func seeds(_ rows: [Row]) -> [Int] { rows.map(\.random) }
        func overdue(_ dates: [Date]) -> [Double] { dates.map(\.timeIntervalSinceNow) }
        func descriptors(_ handles: [FileHandle]) -> [Int32] { handles.map(\FileHandle.fileDescriptor) }
        func cells(_ rows: [[Int]]) -> [Int] { rows.map(\.[Int.random(in: 0...1)]) }
        func inClosure(_ rows: [Row]) -> [Int] { rows.map { $0.random } }
        """
      When the purity of every function is inferred
      Then the verdicts are:
        | function    | verdict | reason                                                      |
        | seeds       | pure    |                                                             |
        | overdue     | refuted | references the nondeterminism marker `timeIntervalSinceNow` |
        | descriptors | refuted | references the side-effect marker `FileHandle`              |
        | cells       | refuted | references the nondeterminism marker `random`               |
        | inClosure   | refuted | references the nondeterminism marker `random`               |

  Rule: Some names count only where they read the clock, or the user's settings

    Scenario: A time zone asked about no date answers for now
      Given the Swift file:
        """swift
        func offset(_ zone: TimeZone) -> Int { zone.secondsFromGMT() }
        func isSummer(_ zone: TimeZone) -> Bool { zone.isDaylightSavingTime() }
        func saving(_ zone: TimeZone) -> Double { zone.daylightSavingTimeOffset() }
        func change(_ zone: TimeZone) -> Date? { zone.nextDaylightSavingTimeTransition }
        func changes(_ zones: [TimeZone]) -> [Date?] { zones.map(\.nextDaylightSavingTimeTransition) }
        func offsetOn(_ zone: TimeZone, _ day: Date) -> Int { zone.secondsFromGMT(for: day) }
        func changeAfter(_ zone: TimeZone, _ day: Date) -> Date? { zone.nextDaylightSavingTimeTransition(after: day) }
        """
      When the purity of every function is inferred
      Then the verdicts are:
        | function    | verdict | reason                                                                  |
        | offset      | refuted | references the nondeterminism marker `secondsFromGMT`                   |
        | isSummer    | refuted | references the nondeterminism marker `isDaylightSavingTime`             |
        | saving      | refuted | references the nondeterminism marker `daylightSavingTimeOffset`         |
        | change      | refuted | references the nondeterminism marker `nextDaylightSavingTimeTransition` |
        | changes     | refuted | references the nondeterminism marker `nextDaylightSavingTimeTransition` |
        | offsetOn    | pure    |                                                                         |
        | changeAfter | pure    |                                                                         |

    Scenario: DateInterval, NSDate and NSUUID made from nothing
      Unlike Date and UUID, these count only with no arguments.

      Given the Swift file:
        """swift
        func interval() -> DateInterval { DateInterval() }
        func bridgedDate() -> NSDate { NSDate() }
        func bridgedNow() -> NSDate { NSDate.now }
        func bridgedID() -> String { NSUUID().uuidString }
        func between(_ start: Date, _ end: Date) -> DateInterval { DateInterval(start: start, end: end) }
        func parse(_ text: String) -> NSUUID? { NSUUID(uuidString: text) }
        """
      When the purity of every function is inferred
      Then the verdicts are:
        | function    | verdict | reason                                                |
        | interval    | refuted | references the nondeterminism marker `DateInterval()` |
        | bridgedDate | refuted | references the nondeterminism marker `NSDate()`       |
        | bridgedNow  | refuted | references the nondeterminism marker `NSDate.now`     |
        | bridgedID   | refuted | references the nondeterminism marker `NSUUID()`       |
        | between     | pure    |                                                       |
        | parse       | pure    |                                                       |

    Scenario: The current calendar, but not a calendar passed in or another type's current
      Given the Swift file:
        """swift
        func year(_ day: Date) -> Int { Calendar.current.component(.year, from: day) }
        func hour(_ day: Date) -> Int { NSCalendar.current.component(.hour, from: day) }
        func language() -> String { NSLocale.current.identifier }
        func yearIn(_ calendar: Calendar, _ day: Date) -> Int { calendar.component(.year, from: day) }
        func level(_ settings: Settings) -> Int { settings.current.level }
        """
      When the purity of every function is inferred
      Then the verdicts are:
        | function | verdict | reason                                                    |
        | year     | refuted | references the nondeterminism marker `Calendar.current`   |
        | hour     | refuted | references the nondeterminism marker `NSCalendar.current` |
        | language | refuted | references the nondeterminism marker `NSLocale.current`   |
        | yearIn   | pure    |                                                           |
        | level    | pure    |                                                           |

    Scenario: A call to formatted uses the user's locale, unless the style is .iso8601
      The type it is called on can't be seen, so another type's formatted() refutes too. A call with using: is
      swift-syntax's, which lays out source code.

      Given the Swift file:
        """swift
        func count(_ number: Int) -> String { number.formatted() }
        func day(_ date: Date) -> String { date.formatted(date: .abbreviated, time: .omitted) }
        func month(_ date: Date) -> String { date.formatted(.dateTime.year().month()) }
        func stamp(_ date: Date) -> String { date.formatted(.iso8601) }
        func stampDay(_ date: Date) -> String { date.formatted(.iso8601.year().month().day()) }
        func source(_ node: Syntax) -> String { node.formatted(using: BasicFormat()).description }
        func property(_ price: Price) -> String { price.formatted }
        func strategy(_ formatter: DateFormatter) -> JSONEncoder.DateEncodingStrategy { .formatted(formatter) }
        """
      When the purity of every function is inferred
      Then the verdicts are:
        | function | verdict | reason                                           |
        | count    | refuted | references the nondeterminism marker `formatted` |
        | day      | refuted | references the nondeterminism marker `formatted` |
        | month    | refuted | references the nondeterminism marker `formatted` |
        | stamp    | pure    |                                                  |
        | stampDay | pure    |                                                  |
        | source   | pure    |                                                  |
        | property | pure    |                                                  |
        | strategy | pure    |                                                  |

  Rule: Some names count only in the form that has the effect

    Packages have their own functions called dump, sleep and time, and their own properties called main and arguments.
    So these names count only where they are written as the library's. debugPrint counts everywhere, except where it
    writes to a string.

    Scenario Outline: <code> is a side effect
      Given the Swift file:
        """swift
        func f() { <code> }
        """
      When the purity of every function is inferred
      Then the verdicts are:
        | function | verdict | reason                                       |
        | f        | refuted | references the side-effect marker `<marker>` |

      Examples:
        | code                                   | marker       |
        | debugPrint("x")                        | debugPrint   |
        | puts("x")                              | puts         |
        | dump(cart)                             | dump         |
        | dump(cart, name: "cart", maxDepth: 2)  | dump         |
        | use(readLine())                        | readLine     |
        | use(readLine(strippingNewline: false)) | readLine     |
        | unlink(path)                           | unlink       |
        | sleep(1)                               | sleep        |
        | Darwin.sleep(1)                        | sleep        |
        | Thread.sleep(forTimeInterval: 1)       | Thread.sleep |
        | Logger().info("x")                     | Logger       |
        | Logger(label: "shop").error("x")       | Logger       |
        | let log = Logger(); log.info("x")      | Logger       |

    Scenario Outline: <code> is nondeterminism
      Given the Swift file:
        """swift
        func f() { <code> }
        """
      When the purity of every function is inferred
      Then the verdicts are:
        | function | verdict | reason                                          |
        | f        | refuted | references the nondeterminism marker `<marker>` |

      Examples:
        | code                                      | marker                  |
        | deck.shuffle()                            | shuffle()               |
        | use(time(nil))                            | time()                  |
        | time(&now)                                | time()                  |
        | use(rand())                               | rand()                  |
        | use(ProcessInfo.processInfo.environment)  | ProcessInfo.processInfo |
        | use(ProcessInfo.processInfo.systemUptime) | ProcessInfo.processInfo |
        | use(ProcessInfo().hostName)               | ProcessInfo()           |
        | read(.processInfo)                        | .processInfo            |
        | use(Bundle.main.bundleIdentifier)         | Bundle.main             |
        | use(text("title", bundle: .main))         | Bundle.main             |
        | use(CommandLine.arguments)                | CommandLine.arguments   |
        | use(CommandLine.argc)                     | CommandLine.argc        |
        | use(CommandLine.unsafeArgv)               | CommandLine.unsafeArgv  |

    Scenario: The same names, used for something else
      Given the Swift file:
        """swift
        func isHot(_ state: ProcessInfo.ThermalState) -> Bool { state == ProcessInfo.ThermalState.critical }
        func title(_ bundle: Bundle) -> String { bundle.main.title }
        func flags(_ call: Call) -> [String] { call.arguments }
        func deal(_ deck: inout [Int], _ dice: inout Seeded) { deck.shuffle(using: &dice) }
        func isShuffle(_ mode: Mode) -> Bool { mode == .shuffle }
        func hours(_ entry: Entry) -> Int { entry.time(in: .hours) }
        func calls(_ options: Options) -> Int { options.puts.count }
        func next(_ reader: Reader) -> String? { reader.readLine() }
        func logger() -> Logger { Logger(label: "shop") }
        """
      When the purity of every function is inferred
      Then the verdicts are:
        | function  | verdict |
        | isHot     | pure    |
        | title     | pure    |
        | flags     | pure    |
        | deal      | pure    |
        | isShuffle | pure    |
        | hours     | pure    |
        | calls     | pure    |
        | next      | pure    |
        | logger    | pure    |

    Scenario: A type's own function is called instead of the library's
      Only this file is looked at. A type's dump in an extension in another file isn't seen, so calling it refutes.
      A function at the top of the file doesn't count. Swift chooses between it and the library's by the types of the
      arguments, and one that wraps the library's has the same name.

      Given the Swift file:
        """swift
        struct Tree {
            func dump(_ depth: Int) -> String { String(depth) }
            func text() -> String { dump(0) }
        }
        extension Tree {
            func title() -> String { dump(1) }
        }
        func sleep(_ hours: Int) -> Int { hours * 60 }
        func night() -> Int { sleep(8) }
        func readLine(prompt: String) -> String { readLine() ?? prompt }
        func timed(_ time: (Int?) -> Int) -> Int { time(nil) }
        """
      When the purity of every function is inferred
      Then the verdicts are:
        | function | verdict | reason                                       |
        | dump     | pure    |                                              |
        | text     | pure    |                                              |
        | title    | pure    |                                              |
        | sleep    | pure    |                                              |
        | night    | refuted | references the side-effect marker `sleep`    |
        | readLine | refuted | references the side-effect marker `readLine` |
        | timed    | pure    |                                              |

    Scenario: Writing into a local string, which is how a description is built up
      An inout stream is the caller's choice. Any other stream is taken for one that prints.

      Given the Swift file:
        """swift
        func built(_ value: Int) -> String { var text = ""; debugPrint(value, to: &text); return text }
        func tree(_ value: Int) -> String { var text = ""; dump(value, to: &text); return text }
        func write<Stream: TextOutputStream>(_ value: Int, to stream: inout Stream) { dump(value, to: &stream) }
        func complain(_ value: Int) { debugPrint(value, to: &standardError) }
        func warn(_ value: Int) { var output = StandardError(); dump(value, to: &output) }
        func printed(_ value: Int) -> String { var text = ""; print(value, to: &text); return text }
        """
      When the purity of every function is inferred
      Then the verdicts are:
        | function | verdict | reason                                         |
        | built    | pure    |                                                |
        | tree     | pure    |                                                |
        | write    | pure    |                                                |
        | complain | refuted | references the side-effect marker `debugPrint` |
        | warn     | refuted | references the side-effect marker `dump`       |
        | printed  | refuted | references the side-effect marker `print`      |

    Scenario: The main bundle or the process as a default value
      Given the Swift file:
        """swift
        func name(in bundle: Bundle = .main) -> String { bundle.name }
        func home(_ process: ProcessInfo = .processInfo) -> String { process.home }
        func nameIn(_ bundle: Bundle) -> String { bundle.name }
        """
      When the purity of every function is inferred
      Then the verdicts are:
        | function | verdict | reason                                                                             |
        | name     | refuted | the default value of `bundle` references the nondeterminism marker `Bundle.main`   |
        | home     | refuted | the default value of `process` references the nondeterminism marker `.processInfo` |
        | nameIn   | pure    |                                                                                    |

  Rule: Other clocks and settings are read with their form, and the reason says what they read

    Scenario Outline: <source> reads <what>
      Given the Swift file:
        """swift
        func f() { use(<source>) }
        """
      When the purity of every function is inferred
      Then the verdicts are:
        | function | verdict | reason                   |
        | f        | refuted | reads <what>: `<marker>` |

      Examples:
        | source                                | what                    | marker                 |
        | DispatchTime.now()                    | a monotonic clock       | DispatchTime.now       |
        | DispatchWallTime.now()                | a monotonic clock       | DispatchWallTime.now   |
        | mach_absolute_time()                  | a monotonic clock       | mach_absolute_time()   |
        | mach_continuous_time()                | a monotonic clock       | mach_continuous_time() |
        | clock_gettime(CLOCK_MONOTONIC, &spec) | a monotonic clock       | clock_gettime()        |
        | gettimeofday(&value, nil)             | a monotonic clock       | gettimeofday()         |
        | ContinuousClock()                     | an ambient clock        | ContinuousClock()      |
        | SuspendingClock()                     | an ambient clock        | SuspendingClock()      |
        | ContinuousClock.now                   | an ambient clock        | ContinuousClock.now    |
        | SuspendingClock.now                   | an ambient clock        | SuspendingClock.now    |
        | Locale.current                        | the ambient environment | Locale.current         |
        | TimeZone.current                      | the ambient environment | TimeZone.current       |

    Scenario: A sleep refutes unless its clock was passed in
      A function that awaits is async, which refutes it first, so a sleep is the reason only inside a Task.

      Given the Swift file:
        """swift
        func wait() { Task { try await Task.sleep(for: .seconds(1)) } }
        func waitOn(_ clock: TestClock) { Task { try await Task.sleep(for: .seconds(1), clock: clock) } }
        func waitOnSystem() { Task { try await Task.sleep(for: .seconds(1), clock: .continuous) } }
        """
      When the purity of every function is inferred
      Then the verdicts are:
        | function     | verdict | reason                                              |
        | wait         | refuted | reads an uninjected clock to sleep on: `Task.sleep` |
        | waitOn       | pure    |                                                     |
        | waitOnSystem | refuted | reads an uninjected clock to sleep on: `Task.sleep` |

    Scenario: An instant or a zone made from its arguments is no reading
      Given the Swift file:
        """swift
        func instant(_ nanoseconds: UInt64) -> DispatchTime { DispatchTime(uptimeNanoseconds: nanoseconds) }
        func zone(_ name: String) -> TimeZone? { TimeZone(identifier: name) }
        """
      When the purity of every function is inferred
      Then the verdicts are:
        | function | verdict |
        | instant  | pure    |
        | zone     | pure    |

  Rule: A Date or UUID that only names a type doesn't count, in a body that uses nothing unknown

    Only these two names are let through, and only in a function outside any type. The rest of the body must use only
    its own names and those the standard library is known to keep still. With construction facts, the package's own
    types and names are known too.

    Scenario: An annotation, an empty collection, a cast and a nested function's signature
      Given the Swift file:
        """swift
        func annotation(_ values: [Int]) -> Int { let day: Date? = nil; return values.count + (day == nil ? 0 : 1) }
        func dictionary(_ values: [Int]) -> Int { let days: [Date: Int] = [:]; return days.count + values.count }
        func empty(_ values: [Int]) -> Int { let seen = [UUID](); return seen.count + values.count }
        func check(_ values: [Any]) -> Int { values.filter { $0 is UUID }.count }
        func cast(_ values: [Any]) -> [Date] { values.compactMap { $0 as? Date } }
        func keyPath(_ dates: [Date]) -> [Double] { dates.map(\Date.timeIntervalSince1970) }
        func history(_ days: [Int], before now: Date) -> [Date] {
            func daysAgo(_ count: Int) -> Date { now.addingTimeInterval(-Double(count) * 86_400) }
            return days.map(daysAgo)
        }
        """
      When the purity of every function is inferred
      Then the verdicts are:
        | function   | verdict |
        | annotation | pure    |
        | dictionary | pure    |
        | empty      | pure    |
        | check      | pure    |
        | cast       | pure    |
        | keyPath    | pure    |
        | history    | pure    |
        | daysAgo    | pure    |

    Scenario: Where the type can make a value by itself, it still counts
      The rule goes by where the type is written. So an as refutes even on a value that is already a Date, because on a
      generic function's result it would choose what is made.

      Given the Swift file:
        """swift
        func now() -> Double { let day: Date = .now; return day.timeIntervalSince1970 }
        func implicit() -> Double { let day: Date = .init(); return day.timeIntervalSince1970 }
        func coerced(_ day: Date) -> Date { day as Date }
        func metatype(_ day: Date) -> Date { let type: Date.Type = type(of: day); return type.init() }
        func filled(_ day: Date) -> [Date] { [Date](repeating: day, count: 2) }
        func nested() -> Int { struct Box { var day: Date }; return 0 }
        func alias() -> Int { typealias Stamp = Date; return 0 }
        """
      When the purity of every function is inferred
      Then the verdicts are:
        | function | verdict | reason                                      |
        | now      | refuted | references the nondeterminism marker `Date` |
        | implicit | refuted | references the nondeterminism marker `Date` |
        | coerced  | refuted | references the nondeterminism marker `Date` |
        | metatype | refuted | references the nondeterminism marker `Date` |
        | filled   | refuted | references the nondeterminism marker `Date` |
        | nested   | refuted | references the nondeterminism marker `Date` |
        | alias    | refuted | references the nondeterminism marker `Date` |

    Scenario: Beside a name it doesn't know, or text made from a value, it still counts
      Text can be formatted in the user's locale. Without the Date, each of these would be pure.

      Given the Swift file:
        """swift
        func member(_ meeting: Meeting) -> Date { let day: Date = meeting.day; return day }
        func text(_ values: [Int]) -> String { let day: Date? = nil; return "\(values.count) \(day == nil)" }
        func memberAlone(_ meeting: Meeting) -> Date { let day = meeting.day; return day }
        func textAlone(_ values: [Int]) -> String { "\(values.count)" }
        """
      When the purity of every function is inferred
      Then the verdicts are:
        | function    | verdict | reason                                      |
        | member      | refuted | references the nondeterminism marker `Date` |
        | text        | refuted | references the nondeterminism marker `Date` |
        | memberAlone | pure    |                                             |
        | textAlone   | pure    |                                             |

    Scenario: Inside a type, it still counts
      With no construction facts, the type around the function isn't known, and it could bring in names of its own.

      Given the Swift file:
        """swift
        func outside() -> Int { let days: [Date: Int] = [:]; return days.count }
        struct Log {
            func inside() -> Int { let days: [Date: Int] = [:]; return days.count }
        }
        """
      When the purity of every function is inferred
      Then the verdicts are:
        | function | verdict | reason                                      |
        | outside  | pure    |                                             |
        | inside   | refuted | references the nondeterminism marker `Date` |

  Rule: Known gaps, where a function is judged pure and shouldn't be

    A row that starts to pass fails its test. Then move it to the scenario above that it belongs with.

    # These names are on the lists, and aren't recognised in this spelling:
    # https://github.com/Joseph-Cursio/SwiftEffectInference/issues/67
    @wip
    Scenario Outline: A spelling that isn't recognised: <spelling>
      Given the Swift file:
        """swift
        <function>
        """
      When the purity of every function is inferred
      Then the verdicts are:
        | function | verdict |
        | f        | refuted |

      Examples:
        | spelling                         | function                                                            |
        | a module that passes a name on   | func f() -> String { SwiftUI.Locale.current.identifier }            |
        | a clock's Instant                | func f() -> ContinuousClock.Instant { ContinuousClock.Instant.now } |
        | a type in parentheses            | func f() -> String { (Locale).current.identifier }                  |
        | .init() for an annotated clock   | func f() { let clock: ContinuousClock = .init(); use(clock) }       |
        | .init() for the result           | func f() -> UUID { .init() }                                        |
        | an initializer passed as a value | func f(_ values: [Int]) { use(values.map(ContinuousClock.init)) }   |
        | a file handle passed in          | func f(_ handle: FileHandle, _ data: Data) { handle.write(data) }   |

    # A Set's or Dictionary's order changes each time the program runs, so these return a different array. Should the
    # verdict be refuted, or something weaker? This is what happens today:
    # https://github.com/Joseph-Cursio/SwiftEffectInference/issues/69
    @undecided
    Scenario: An array in the order of a set or a dictionary
      Given the Swift file:
        """swift
        func unique(_ values: [Int]) -> [Int] { Array(Set(values)) }
        func winners(_ best: [String: Int]) -> [Int] { Array(best.values) }
        """
      When the purity of every function is inferred
      Then the verdicts are:
        | function | verdict |
        | unique   | pure    |
        | winners  | pure    |

    # A hash is the same all through one run of the program, and different in the next. Should the verdict be refuted,
    # or something weaker? It is the same question as for the order above. This is what happens today:
    # https://github.com/Joseph-Cursio/SwiftEffectInference/issues/70
    @undecided
    Scenario: A hash value
      Given the Swift file:
        """swift
        func bucket(_ key: String) -> Int { key.hashValue % 16 }
        func digest(_ key: String) -> Int { var hasher = Hasher(); hasher.combine(key); return hasher.finalize() }
        """
      When the purity of every function is inferred
      Then the verdicts are:
        | function | verdict |
        | bucket   | pure    |
        | digest   | pure    |
