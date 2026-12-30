Feature: Filling a value that the function made itself
  A function that fills a value of its own and returns it can run twice without harm: each run starts with a new value.
  So append on an array made in the function isn't guessed to be unsafe, as collections.feature shows.

  The same is true of any other value that a function makes for itself, such as Data, a URL or a struct of the project.
  The scenarios tagged @wip show what the library should say about those. The others show what has to stay unsafe.

  Rule: Filling a value of its own doesn't make a function unsafe

    # Today append, insert and update are guessed nonIdempotent here, from their names, because only arrays, sets,
    # dictionaries and strings are known. A tool then warns about code that does nothing but build a value:
    # https://github.com/Joseph-Cursio/SwiftEffectInference/issues/133
    @wip
    Scenario: Nothing is guessed about filling Data, a URL, a hasher or a set of numbers
      Given the Swift file:
        """swift
        import CryptoKit
        import Foundation

        func thumbnail(of photo: Data) -> Data {
            var bytes = Data()
            bytes.append(photo.prefix(100))
            return bytes
        }
        func photoFile(name: String) -> URL {
            var file = URL(fileURLWithPath: "/photos")
            file.append(path: name)
            return file
        }
        func fingerprint(of photo: Data) -> SHA256.Digest {
            var hasher = SHA256()
            hasher.update(data: photo)
            return hasher.finalize()
        }
        func openingDays() -> IndexSet {
            var days = IndexSet()
            days.insert(6)
            return days
        }
        """
      When the effect of every call is inferred
      Then the calls are:
        | call            | effect     |
        | Data            | idempotent |
        | bytes.append    | none       |
        | photo.prefix    | none       |
        | URL             | none       |
        | file.append     | none       |
        | SHA256          | none       |
        | hasher.update   | none       |
        | hasher.finalize | none       |
        | IndexSet        | none       |
        | days.insert     | none       |

    # Today receipt.insert and receipt.update are guessed nonIdempotent, though the file shows that Receipt is a struct
    # and that both methods only change the receipt itself:
    # https://github.com/Joseph-Cursio/SwiftEffectInference/issues/133
    @wip
    Scenario: Nor about filling a struct of the project
      Given the Swift file:
        """swift
        struct Receipt {
            var lines: [String] = []
            var total = 0
            mutating func insert(_ line: String) { lines.append(line) }
            mutating func update(total: Int) { self.total = total }
        }

        func makeReceipt(for order: Order) -> Receipt {
            var receipt = Receipt()
            receipt.insert(order.name)
            receipt.update(total: order.price)
            return receipt
        }
        """
      When the effect of every call is inferred
      Then the calls are:
        | call           | effect |
        | lines.append   | none   |
        | Receipt        | none   |
        | receipt.insert | none   |
        | receipt.update | none   |

    # Today makeReceipt and showReceipt are nonIdempotent, resting on a guess. makeLines does the same with an array,
    # and is left alone:
    # https://github.com/Joseph-Cursio/SwiftEffectInference/issues/133
    @wip
    Scenario: So neither the function that builds the value nor its caller is unsafe
      Given the Swift file:
        """swift
        struct Receipt {
            var lines: [String] = []
            mutating func insert(_ line: String) { lines.append(line) }
        }

        func makeLines(for order: Order) -> [String] {
            var lines: [String] = []
            lines.append(order.name)
            return lines
        }
        func makeReceipt(for order: Order) -> Receipt {
            var receipt = Receipt()
            receipt.insert(order.name)
            return receipt
        }
        func showReceipt(for order: Order) -> String { makeReceipt(for: order).lines.joined() }
        """
      When effects are followed from function to function
      Then the bodies give:
        | function    | effect |
        | insert      | none   |
        | makeLines   | none   |
        | makeReceipt | none   |
        | showReceipt | none   |

  Rule: What reaches beyond the function's own value is still guessed

    Except for an array, a set, a dictionary or a string in a property of the function's own type: collections.feature
    shows that nothing is guessed about those, though a second run adds to them again.

    Scenario: A value that the caller, or anyone else, keeps
      A second run adds to it again.

      Given the Swift file:
        """swift
        final class Album {
            var bytes = Data()
        }

        func add(_ photo: Data, to file: inout Data, album: Album) {
            file.append(photo)
            album.bytes.append(photo)
        }
        """
      When the effect of every call is inferred
      Then the calls are:
        | call               | effect        |
        | Data               | none          |
        | file.append        | nonIdempotent |
        | album.bytes.append | nonIdempotent |

    Scenario: A mailer made in the function still sends mail
      It is new each time, and so is the letter that arrives. Neither send changes the mailer itself.

      Given the Swift file:
        """swift
        struct Mailer {
            func send(_ letter: Letter) { office.deliver(letter) }
        }
        final class Newsletter {
            func send(_ letter: Letter) { office.deliver(letter) }
        }

        func welcome(letter: Letter) {
            let mailer = Mailer()
            mailer.send(letter)
            let newsletter = Newsletter()
            newsletter.send(letter)
        }
        """
      When the effect of every call is inferred
      Then the calls are:
        | call            | effect        |
        | office.deliver  | none          |
        | office.deliver  | none          |
        | Mailer          | none          |
        | mailer.send     | nonIdempotent |
        | Newsletter      | none          |
        | newsletter.send | nonIdempotent |

  Rule: An author can say that the function is safe to run twice

    Scenario: Its callers then go by what it declares, not by the guess
      Given the Swift file:
        """swift
        /// @lint.effect idempotent
        func fingerprint(of photo: Data) -> SHA256.Digest {
            var hasher = SHA256()
            hasher.update(data: photo)
            return hasher.finalize()
        }

        func isSame(_ photo: Data, _ other: Data) -> Bool {
            fingerprint(of: photo) == fingerprint(of: other)
        }
        """
      When the effect of every function is inferred from its body
      Then the symbol table has:
        | signature        | effect     | source            |
        | fingerprint(of:) | idempotent | declared          |
        | isSame(_:_:)     | idempotent | its body, depth 1 |
