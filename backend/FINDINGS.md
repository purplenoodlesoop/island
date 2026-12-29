# What Kelp made hard

Written while writing this backend, for the language and its library to learn
from. Each entry has what was written and what should have been.

## Open

**A file cannot be built into a program.** The first plan for Protocol Buffers
needed the compiled `.proto` at run time. Generated types made it unnecessary, but
a word list, a web page or a schema will need it. Wished for: a constant,
`Bytes schema = File.embedded("schema.bin")`, read when the program is built.

**Bytes cannot be given to Go as a string.** Go's `crypto/hkdf` takes its info as
a `string` that holds any bytes, here two raw keys. A Kelp `String` is always valid
UTF-8, so nothing can be passed. The wrapper uses the older `x/crypto/hkdf`, which
takes bytes. Wished for: `Go.bytesAsString`, usable only as an argument to Go.

**A variant cannot state its name in JSON.** `String id as "user_id"` names a field, and
a variant has no such thing. The desktop app's protocol has a call, an answer and a piece
of news named `state`, and two types of one module cannot both have a `State`. Each got a
module of its own, which reads well: `Reply.State`, `News.State`. The code `nolock` had
to become a variant `Nolock`. With `VariantAsField`, three hundred lines of JSON became the types
themselves.

**Whether an `Option` has a value cannot be asked of every value.** `helper.tunnel != None`
is refused when the tunnel holds a private key, which has no `Eq`, though the question
never looks inside. A `match` with two arms does it. Wished for: `Option.isSome`, or a
test of a pattern as an expression.

**A name that two imported types share is ambiguous even where the type is known.**
`match request { Handshakes -> ... }` is refused when another imported type has a
`Handshakes` too, although `request` can only be of one of them.

**An import list cannot go on in the next line.** Five names from one module make a
line too long, and a line break inside the parentheses is a syntax error, "unclosed
(". The module had to be written before each name instead.

**Closing brackets take a fifth of the lines.** Of the coordinator's first 1,694 lines, 370
were only `)`, `}` or `),`. Each comes from a call whose arguments do not fit in 100
characters, which then has a line for each argument and one for the bracket. Code
that builds messages is mostly that. Worth trying: filling lines with arguments, or
ending the last argument's line with the brackets.

**Other patterns, counted in the coordinator.** `State.update((edge) -> Edge(...edge,
field = change(edge.field)))` stands in 20 places and takes 47 lines. A field that can
be named, `State.change(Edge.streams, (streams) -> ...)`, would leave about 20. No
other pattern of the code came to more than ten lines; the brackets above are the only
large one.

**Two kinds of failure in one action.** With `Fail<A>` and `Fail<B>` in the action's row,
`try` is refused, "it is not known which Fail try takes". That is better than the
silent choice it once made, but no annotation decides it: the ways out are a `try`
inside a `try`, or one error type for the function.

**A name for the value of before.** `State.update((edge) -> ...)` is refused where
`edge` is bound already, usually to `State.get()`, so the parameter is `before` or
`current`, whichever reads less wrong.

**A test cannot have a file of the project beside it.** Files from outside come
through `testFiles` and the variable `KELP_TEST_FILES`, which outside the project's
shell has to be set by hand.

**A test cannot have a program beside it.** The tests of SSH run `ssh-keygen`, which
Nix does not have in its sandbox. It comes as one of the `testFiles` now, and the test
puts its path in the place of the name. Wished for: `testPrograms`, on the tests'
search path.

**A guard cannot use a function that was passed in.** With `byteAt` of type
`Option<Byte> fn[r](Int)`, `Some(b) if isEnd(byteAt) -> ...` is refused, since a
guard must be pure and `r` could be anything. That is right, and the note says what
to do, but every reader that is given to a function meets it.

**A task cannot be told to stop.** A member that wakes ends the calls it made before the
sleep. `Task` has no `cancel`, so each call races with a channel of its own that is
closed to end it, and a map of those channels has to be kept (`Island.Member.Server`).
Wished for: `Task.cancel(task)`.

**Arrays of functions do not join.** A function that performs less fits wherever one
that performs more is expected, and in `[first, second]` too. But `calls ++ others` is
refused when the functions of one perform more, until each is wrapped in
`(send) -> source(send)`. Arrays never change, so it would be safe.

**An import that nothing uses stays unnoticed.** After one change of types 23 of them
were left, found by a script that removed each and checked again. Wished for: a
warning, and `kelp fmt` or a fix that removes them.

## Compiler bugs

**A constant takes the value of its namesake.** Under Nix, where each module is
compiled by itself, a constant has the value of one with the same name in a module
that is imported. `kelp test` is right, so only CI showed it: home waited a minute,
the `retry` of another module, where its own said 30 seconds. Mended in Kelp
the same day.

**A private variant type broke builds one module at a time.** A type such as
`type _Letter = _Happened(Event event) | _TimeToLook` compiled with `kelp build` and
`kelp test`, and not under Nix: Go does not export names that begin with `_`, and
the implementation is another Go package than the interface. Mended in Kelp.

## Settled while writing

- Go could not call Kelp: a library is the handler of an effect, whose operations Go
  calls (the repository's `DESIGN.md`, "The Go inside the apps").
- An address, a key or a time had to say to JSON, the database, messages and options
  each that it is a text: `Textual`, and a file beside the `.proto` that gives fields
  their types (`Island/Wire.types`).
- Go functions whose error never comes needed four lines each: `Go.sure`.
- One missing Go package gave many errors, and a module used without its import a note
  that led astray: one error now, and the import as its fix.
- A parameter that is not used needed a name: it is `_`.
- `Chan.send` gave a `Bool` that nobody asked for, and a block could not end in
  `_ = ...`: three modules each had a function around it.
- A Go buffer had no length and no access by position: `Go.bytesLength` and
  `Go.bytesGet`.
- Go's `runtime/secret` could not be reached: `Go.erasing`.
- A function that returns routes needing an effect had no type: `Route<[Store]>`.
- `None` sorted after every `Some`; it comes first now, as "no handshake yet" should.
- A lambda takes a tuple apart in its parameters, `((index, item)) -> ...`. It could
  before too, and nothing said so.
- `kelp deps` named a command that left out what a module needs in turn.
- A wrapper could not be pure: `Go.pure(reason, action)`.
- An opaque type wrote its own `Eq`, six lines each: an instance without a body.
- The formatter took patterns apart: its new layout made these files 100 lines
  shorter.

## Good

- An opaque type without `Show` keeps a secret out of logs at compile time.
- `Random.runSeeded` makes a test of drawing at random one line.
- Exhaustive matches and opaque types moved mistakes to the compiler. Of the
  mistakes that only tests found, one was the order of `None`, and one was a rule
  copied without the time it depends on.
- Derived JSON read `deployment.json` and wrote the log store's format on the
  first run.
- Checking an unchanged module takes 0.03 s; the first tests ran in under 2 s.
