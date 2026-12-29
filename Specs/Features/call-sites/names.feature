Feature: Guessing a call's effect from its name
  Most functions declare no effect. For a call to one of those, CallSiteEffectInferrer can still make a guess from the
  way the call is written: mailer.send(letter) most likely does something that shouldn't happen twice. It can't see the
  function's code or the receiver's type.

  A wrong guess bothers someone who asked for nothing, so it only guesses where the name says a lot, and says nothing
  about the rest. The reason is for a message that tells the author what the guess rests on. It never guesses pure or
  externallyIdempotent, which only an author can declare.

  An effect the author declared comes first, and it is for the caller to look for one before asking for a guess.

  Rule: A verb for making, sending or starting something is nonIdempotent

    Scenario: The fourteen verbs
      Given the Swift file:
        """swift
        create(user)
        insert(row)
        append(line)
        publish(event)
        enqueue(job)
        post(message)
        send(letter)
        stop(server)
        destroy(session)
        update(profile)
        submit(form)
        start(engine)
        complete(order)
        register(device)
        """
      When the effect of every call is inferred
      Then the calls are:
        | call     | effect        | reason                          |
        | create   | nonIdempotent | from the callee name `create`   |
        | insert   | nonIdempotent | from the callee name `insert`   |
        | append   | nonIdempotent | from the callee name `append`   |
        | publish  | nonIdempotent | from the callee name `publish`  |
        | enqueue  | nonIdempotent | from the callee name `enqueue`  |
        | post     | nonIdempotent | from the callee name `post`     |
        | send     | nonIdempotent | from the callee name `send`     |
        | stop     | nonIdempotent | from the callee name `stop`     |
        | destroy  | nonIdempotent | from the callee name `destroy`  |
        | update   | nonIdempotent | from the callee name `update`   |
        | submit   | nonIdempotent | from the callee name `submit`   |
        | start    | nonIdempotent | from the callee name `start`    |
        | complete | nonIdempotent | from the callee name `complete` |
        | register | nonIdempotent | from the callee name `register` |

    Scenario: Whatever it is called on
      Except a collection from the standard library, which collections.feature is about.

      Given the Swift file:
        """swift
        mailer.send(letter)
        self.office.mailer.send(letter)
        mailer?.send(letter)
        mailers[0].send(letter)
        findMailer().send(letter)
        """
      When the effect of every call is inferred
      Then the calls are:
        | call                    | effect        |
        | mailer.send             | nonIdempotent |
        | self.office.mailer.send | nonIdempotent |
        | mailer?.send            | nonIdempotent |
        | mailers[0].send         | nonIdempotent |
        | findMailer().send       | nonIdempotent |
        | findMailer              | none          |

    Scenario: It can start a longer name, if a capital letter follows
      Otherwise it is most likely another word.

      Given the Swift file:
        """swift
        sendEmail(letter)
        store.createUser(name)
        startURLSession()
        sending(letter)
        createdAt(place)
        postalCode(address)
        post3(letter)
        update_user(name)
        resend(letter)
        Create(name)
        """
      When the effect of every call is inferred
      Then the calls are:
        | call             | effect        | reason                                                     |
        | sendEmail        | nonIdempotent | from the callee-name prefix `send` (in `sendEmail`)        |
        | store.createUser | nonIdempotent | from the callee-name prefix `create` (in `createUser`)     |
        | startURLSession  | nonIdempotent | from the callee-name prefix `start` (in `startURLSession`) |
        | sending          | none          |                                                            |
        | createdAt        | none          |                                                            |
        | postalCode       | none          |                                                            |
        | post3            | none          |                                                            |
        | update_user      | none          |                                                            |
        | resend           | none          |                                                            |
        | Create           | none          |                                                            |

    Scenario: A start that is a place or a time is not something being started
      The name has to end there, or go on with "of" or "for". Any other word that follows is what is started.
      None of the verbs goes on with "of", so a name that does, such as startOfBody, never counts.

      Given the Swift file:
        """swift
        node.startLocation(converter)
        calendar.startOfDay(date)
        tree.startIndex(key)
        startTime(process)
        startDateForRule(rule)
        startOfBody(page)
        manager.startLocationUpdates()
        startTimer(clock)
        encoder.startValue()
        """
      When the effect of every call is inferred
      Then the calls are:
        | call                         | effect        | reason                                                          |
        | node.startLocation           | none          |                                                                 |
        | calendar.startOfDay          | none          |                                                                 |
        | tree.startIndex              | none          |                                                                 |
        | startTime                    | none          |                                                                 |
        | startDateForRule             | none          |                                                                 |
        | startOfBody                  | none          |                                                                 |
        | manager.startLocationUpdates | nonIdempotent | from the callee-name prefix `start` (in `startLocationUpdates`) |
        | startTimer                   | nonIdempotent | from the callee-name prefix `start` (in `startTimer`)           |
        | encoder.startValue           | nonIdempotent | from the callee-name prefix `start` (in `startValue`)           |

    Scenario: "post" can also mean "after"
      What a postProcess does to its argument, if anything, isn't known. It doesn't post it, though.

      Given the Swift file:
        """swift
        postProcess(tokens)
        postProcessTokens(tokens)
        block.postDominates(other)
        client.postStatus(status)
        """
      When the effect of every call is inferred
      Then the calls are:
        | call                | effect        | reason                                               |
        | postProcess         | none          |                                                      |
        | postProcessTokens   | none          |                                                      |
        | block.postDominates | none          |                                                      |
        | client.postStatus   | nonIdempotent | from the callee-name prefix `post` (in `postStatus`) |

    Scenario: SwiftUI's submitLabel and submitScope submit nothing
      Given the Swift file:
        """swift
        field.submitLabel(next)
        form.submitScope()
        form.submitAnswers()
        """
      When the effect of every call is inferred
      Then the calls are:
        | call               | effect        | reason                                                    |
        | field.submitLabel  | none          |                                                           |
        | form.submitScope   | none          |                                                           |
        | form.submitAnswers | nonIdempotent | from the callee-name prefix `submit` (in `submitAnswers`) |

    Scenario: Verbs that can be meant either way are left alone
      A PUT request can be repeated safely, and a cache can save twice. frameworks.feature says when save and delete
      count.

      Given the Swift file:
        """swift
        store.save(note)
        store.delete(note)
        store.put(note)
        store.store(note)
        file.write(note)
        list.remove(note)
        cart.add(note)
        """
      When the effect of every call is inferred
      Then the calls are:
        | call         | effect |
        | store.save   | none   |
        | store.delete | none   |
        | store.put    | none   |
        | store.store  | none   |
        | file.write   | none   |
        | list.remove  | none   |
        | cart.add     | none   |

    Scenario: An enum case with the same name only builds a value
      With its type in front, it can't be told from a static function that does something, such as User.create(name).

      Given the Swift file:
        """swift
        apply(.update(note))
        apply(.insert(note))
        apply(.sendEmail(letter))
        apply(Change.update(note))
        """
      When the effect of every call is inferred
      Then the calls are:
        | call          | effect        |
        | apply         | none          |
        | .update       | none          |
        | apply         | none          |
        | .insert       | none          |
        | apply         | none          |
        | .sendEmail    | none          |
        | apply         | none          |
        | Change.update | nonIdempotent |

  Rule: A name that promises the same result every time is idempotent

    Scenario: upsert, setIfAbsent and replace, but no longer name
      Given the Swift file:
        """swift
        table.upsert(row)
        cache.setIfAbsent(key, value)
        table.replace(row)
        table.upsertAll(rows)
        table.replaceRow(row)
        """
      When the effect of every call is inferred
      Then the calls are:
        | call              | effect     | reason                             |
        | table.upsert      | idempotent | from the callee name `upsert`      |
        | cache.setIfAbsent | idempotent | from the callee name `setIfAbsent` |
        | table.replace     | idempotent | from the callee name `replace`     |
        | table.upsertAll   | none       |                                    |
        | table.replaceRow  | none       |                                    |

  Rule: Writing to a log is observational, if both the method and what it is called on look like it

    Scenario: The methods that write to a log
      Given the Swift file:
        """swift
        logger.trace("x")
        logger.debug("x")
        logger.info("x")
        logger.notice("x")
        logger.warning("x")
        logger.error("x")
        logger.critical("x")
        logger.fault("x")
        logger.log("x")
        logger.flush()
        """
      When the effect of every call is inferred
      Then the calls are:
        | call            | effect        | reason                                        |
        | logger.trace    | observational | from logger-shaped receiver `logger.trace`    |
        | logger.debug    | observational | from logger-shaped receiver `logger.debug`    |
        | logger.info     | observational | from logger-shaped receiver `logger.info`     |
        | logger.notice   | observational | from logger-shaped receiver `logger.notice`   |
        | logger.warning  | observational | from logger-shaped receiver `logger.warning`  |
        | logger.error    | observational | from logger-shaped receiver `logger.error`    |
        | logger.critical | observational | from logger-shaped receiver `logger.critical` |
        | logger.fault    | observational | from logger-shaped receiver `logger.fault`    |
        | logger.log      | observational | from logger-shaped receiver `logger.log`      |
        | logger.flush    | none          |                                               |

    Scenario: The name just before the method is the one that has to look like a logger
      No import is needed, since a logger often comes with something else, as in context.logger.

      Given the Swift file:
        """swift
        Log.info("x")
        requestLogger.info("x")
        os_log.info("x")
        context.logger.info("x")
        logger.store.info("x")
        store.info("x")
        info("x")
        log("x")
        """
      When the effect of every call is inferred
      Then the calls are:
        | call                | effect        | reason                                           |
        | Log.info            | observational | from logger-shaped receiver `Log.info`           |
        | requestLogger.info  | observational | from logger-shaped receiver `requestLogger.info` |
        | os_log.info         | observational | from logger-shaped receiver `os_log.info`        |
        | context.logger.info | observational | from logger-shaped receiver `logger.info`        |
        | logger.store.info   | none          |                                                  |
        | store.info          | none          |                                                  |
        | info                | none          |                                                  |
        | log                 | none          |                                                  |

    Scenario: A category of a logger's type is a logger, whatever its name
      The type's name has to end in log or logger.

      Given the Swift file:
        """swift
        Logger.login.error("x")
        AppLog.network.info("x")
        LogStore.shared.info("x")
        """
      When the effect of every call is inferred
      Then the calls are:
        | call                 | effect        | reason                                            |
        | Logger.login.error   | observational | from logger-shaped receiver `Logger.login.error`  |
        | AppLog.network.info  | observational | from logger-shaped receiver `AppLog.network.info` |
        | LogStore.shared.info | none          |                                                   |

    Scenario: Another word with log in it isn't a logger
      Given the Swift file:
        """swift
        catalog.info()
        dialog.error("x")
        loginService.error("x")
        """
      When the effect of every call is inferred
      Then the calls are:
        | call               | effect |
        | catalog.info       | none   |
        | dialog.error       | none   |
        | loginService.error | none   |

  Rule: A call of something without a name has no effect to guess

    Scenario: A closure from an array, or one that another call returns
      Given the Swift file:
        """swift
        handlers[0](event)
        makeHandler()(event)
        """
      When the effect of every call is inferred
      Then the calls are:
        | call          | effect |
        | handlers[0]   | none   |
        | makeHandler() | none   |
        | makeHandler   | none   |
