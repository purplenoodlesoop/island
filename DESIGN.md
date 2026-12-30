# Design

The programs here implement the island protocol: the coordinator, the
hub's agent and the command line in
[Kelp](https://github.com/purplenoodlesoop/kelp), the app in Flutter for
Android, macOS and Linux, and NixOS modules for the edge, the hub and the machines.
What every party does and may trust is the protocol's
[SPEC.md](protocol/SPEC.md); this
document says how the programs do it, and what they add on top. *Home* is
the machine that the protocol calls the hub.

## The network descriptor here

The operator writes the descriptor in the app's `deployment.json` form from
the edge's and the hub's public keys (`network` in the NixOS module,
`--network` for `install`). `island-coordinator invite` prints the invitation
as text and as a QR code for the approved version. A pinned build shows the
offer it makes on its own Your devices screen.

- **Builds.** A build with `mobile/assets/deployment.json` is pinned to that
  island: it refuses another island's invitation, and when it holds no
  descriptor yet (a fresh install, or one from before the descriptor) it
  stores the one made from that file, so those carry on without
  re-enrolling. Once a device holds a descriptor, the file never replaces
  it: a rebuilt deployment that differs from the held one is offered for
  approval like any other change, and takes effect only when two
  trusted devices approve it. Re-seeding on every launch would let any
  build, including one with a stale file, roll the island's pins back past
  an approved change without anyone signing; the build is as trusted as the
  device, but not more than the two devices that approve. A build without
  the file, the public app, joins any island from an invitation and uses
  what it stored; installed over a pinned build with the same signing key,
  it finds the descriptor that build stored.
- `island join <invitation> --network <file>` (or `--invite <text>`)
  fetches it the same way, over TLS it cannot yet pin, or in plaintext from
  an edge that serves enrolment without TLS (the request carries only the
  code's digest, and the answer counts only if its digest is the
  invitation's), checks it and saves it. It then enrols over TLS pinned to
  the certificate in that descriptor, as the apps do, and `island follow
  --network <file>` takes every pin from it and calls the coordinator over
  TLS pinned the same way; only a descriptor with no certificate means
  plaintext. The older flags still work, in plaintext.
- **Approving in the app.** Your devices shows each offer as a pending
  change, worded from the device's own copy, for example
  `Adds machine nas · 10.20.0.5`, `Replaces the edge's certificate` or
  `Replaces home's directory key`, with who offered it and "Approve it only
  if you made this change". Trust signs a roster naming the offer, linked to
  the version the device holds; it waits on the edge as a proposal, which a
  second trusted device shows with the same words and confirms, or the
  recovery phrase does. Both devices check every rule of the protocol's
  "New versions of the descriptor" before they sign. A waiting proposal is countersigned, never replaced: while the
  members list carries a proposal one version past the roster the device
  holds, that passes every check above and whose carried version has an
  offer's content, that offer is not shown, so the proposal's Confirm is
  the only way to sign that version on the screen; and Trust on an offer
  first asks the edge again and, when a proposal like that is waiting,
  confirms it instead of signing a second one when it changes nothing but
  the network (when this device already signed it, it signs nothing and
  says it waits for a second device; when it changes anything else, such
  as who can approve or who is a member, it signs nothing and points to
  the proposal's card, which lists every change). A proposal that fails a
  check hides no offer, and Trust then signs a new version as before.
- **Approving from the command line.** `island network --trust <file>
  (--lock <dir>)... [--phrase] [--from <descriptor>] [--out <file>]
  show | propose --network <file> | approve --proposal <file>` reads the
  hub's whole history verified from the pinned lock keys, prints the
  change in the same words, asks for a typed `yes`, and signs with every
  lock key given. With enough signatures it delivers to the hub; with one it
  saves the proposal for a second lock key to `approve`. `--from` gives the
  version in force when no carried copy of it is in the history, as for an
  island that still keeps its first.

What the owner's machines need when the descriptor changes: edit the
deployment as before (on the edge, the `network` file) and restart the
coordinator; it offers the new version and serves the old one until two
trusted devices approve. Keys the old version names must keep working until
then: a new edge certificate, ML-KEM key or hub directory key takes effect on
devices only after the approval, so an operator who rotates one keeps the old
one serving meanwhile, or accepts that devices wait until they approve.

## Lock keys on each platform

A lock key signs only after Touch ID, a fingerprint or the device's code,
asked for every signature: on macOS the keychain item itself demands it, on
Android the keystore key is bound to each use, on Linux the helper keeps each
user's 64 bytes of seeds in `/var/lib/island-tunnel`, readable by root alone,
and signs only once polkit's `dev.island.sign` (`auth_self`) says yes for the
asking process, with the app's reason as the dialog's message. Signing from
the recovery phrase needs no polkit: the words are the authority.

The Your devices screen lists approved members from the verified roster, and
devices waiting for approval with their fingerprint. A device that can
approve renames any device from its row's menu; `island roster rename
--public-key <key> --name <name>` does the same from the command line.

The recovery phrase:

- Setting it up: on a trusted device, Your devices, Recovery phrase, Set up.
  The app shows the words (a copy goes to the clipboard marked sensitive and
  is cleared after a minute), offers the derived public key as a recovery
  lock key, and signs a roster trusting it in place of any earlier one;
  another trusted device confirms. Without an app, `island lock-keygen
  --recovery --out <dir> --name <name>` draws a phrase, writes its words to
  `<dir>/phrase` (readable by its owner alone) and only the public halves
  beside it, never a private key, so `island roster trust-lock --key <dir>
  --recovery`, signed by two lock keys, trusts it; the words then leave the
  machine. It refuses a directory that already holds a lock key, and leaves
  the mode of a directory it did not make.
- Using it: wherever a change waits for a second trusted device, the app
  takes the 24 words instead, checks they make the roster's recovery key,
  and countersigns. `island roster --phrase` reads the words from standard
  input, never the command line, reads the hub's whole history over the
  island, verifies it from the pinned lock keys, prints the full change,
  asks for a typed `yes`, signs and delivers to the hub. `--lock` still
  signs with a lock key kept in files, and given twice signs with both, as
  a change to the lock keys needs. Nothing on the edge can sign.

## The command-line member

`island follow`, used by the VM test, applies the apps' rules: neighbours
only from a roster it verifies from a pinned trust file or the network file
its join saved, every endpoint only from the hub's signed directory. Started
from a network file, it rejoins the edge on start, before pairing with home,
and again a second after each burst of real network changes the kernel
reports (rtnetlink: an interface coming, going, up or down, an address added,
removed or becoming usable; an address refreshed by a router advertisement is
none) and when logind sends `PrepareForSleep(false)` after a sleep. It issues
each rejoin one second past its last one when two fall in the same second, so
the edge never refuses the second as a replay.

Like a machine it runs on events, not clocks: one WireGuard sampler, home's
directory stream (`Hub.WatchDirectory`, opened again on every network event
or wake), the edge's members stream (opened again likewise or when the link
to the edge comes alive, and taken as gone after 75 s without a word), and a
routing pass on each transition or piece of news. It pairs with home on the
two-minute policy and at once on a silent link to home. After a wake or a
network change it starts that link afresh on its key and agrees a new one
once the link has settled ("Waking"), and ends a pairing already in flight; a
failed pairing with home is tried again on the protocol's ladder (5, 10, 20, 40, then every
60 s), each retry logged. A new key with home that no handshake followed in
three minutes is rolled back and logged once as home unreachable at its
endpoint. A failed pairing with a neighbour is tried again on the next news
in home's directory or the edge's members stream (a message that changes
what it holds; a stream's heartbeat is no news), a network change, or a link
coming alive, with one logged backstop a minute later. It reads the roster
when the directory's version is newer. A member asleep for longer than the
edge's ten-minute backstop is whole within 5 s of waking (the VM test).

With `--names <file>` it keeps the members' names there for the machine's own
resolver, `<address> <name>.<domain>` a line, as home does for its own, and
writes it when a verified roster changes them. So names need neither home nor
the edge. `--domain` is `island` unless the island has another.

## The standby

[docs/standby.md](docs/standby.md) says why it is as it is. On the edge
`Island.Coordinator.Standby` decides in `step`, at each look at WireGuard, which
passages there are; `Server` opens and closes the sockets by the difference, as
it does with peers and the disk, and `Island.UdpPassage` carries the datagrams.
In a member the way through the edge is one more ladder (`Ladder.past`), which
takes the place of the usual one while `Node.isHomeSilent`; a link through the
edge counts as direct only then, and only while its door is the one the edge
last named, so nothing has to remember to end it. The apps do the same in
`Plan`; the list then says `Through the edge, sealed`. They do not answer names
while home is silent.

It is set with `services.island.coordinator.standby = { first = 7500; last =
7699; }` or `install --standby 7500-7699`, two ports for each pair of members.
The module opens them in the firewall.

## Machines and limited members here

A machine opts in to direct links with `services.island.machine` (`island
machine`). Limited members are declared on the edge with
`services.island.coordinator.limited`, and the edge's command line opens an
invitation for an address with `island-coordinator invite --address
<address>` over the admin socket. The hub names itself and each machine by
`services.island.agent.name`, `services.island.agent.machines.*.name` and
`services.island.agent.edge.name`. `island ssh run` reaches the hub from a
privileged port; the hub's agent signs SSH certificates with OpenSSH's
`ssh-keygen`, as the protocol says.

## What the servers do (`backend/`)

- **One WireGuard sampler per machine.** WireGuard announces nothing about
  handshakes, so the edge and the hub's agent each read their interface
  once a second in one place and publish only transitions: a peer's
  endpoint changed, a new handshake, a link became alive, a link went
  silent (no handshake for 180 s, WireGuard's reject-after time), and a
  peer forgotten (gone from the interface, or its endpoint cleared), each
  once. A forgotten peer is not a link coming alive or moving, so it does
  not retry a failed publish. Within one sample of a peer being forgotten
  the edge no longer offers its old endpoint as a pairing hint, also when
  the same key enrols again and has not handshaken yet. A peer
  first seen without a recent handshake is not silent until it has had
  those 180 s. Nothing else in the edge or the agent reads handshakes or
  endpoints; what used to poll waits on those transitions, on netlink or
  on its stream, with at most one backstop timer per chain, which says in
  the log when it found something left to do (`docs/reactive.md`). The
  command-line member keeps one sampler of its own, and its link to the
  edge, its routing, its pairing and its roll-back all wait on it.
- Picks the hub's peer by its public key and notices a change of the hub's
  endpoint at the sampler's next transition. Reading local kernel state is
  cheap; nothing is asked over the network. `WatchPeers` carries where the
  edge sees the hub, so the hub's agent hears of a move at once.
- Puts its WireGuard peers back to what its store says when a device enrols
  or is removed, and compares the two with every look, so that what somebody
  else changed is right again within a second.
- Serves `Island` on the edge's island address only, never on a public
  address, to callers that hold their link's key (the call tag above). Waiting
  devices see only their own entry: no roster, no neighbours, no endpoints.
- Keeps enrolled devices with their public key, address and the keys of their
  links to the edge, and every signed roster it holds, in SQLite on the
  edge. The edge's own WireGuard peers follow the store. It keeps no key
  between members or with the hub.
- **The hub agent** runs on the hub. It holds a `WatchPeers` stream from the coordinator, verifies every roster
  itself and keeps the hub's WireGuard peers equal to the roster's members.
  Machines declared in the host's configuration are left alone. It also:
  - asks two HTTPS services at once for the home line's address when it
    starts, when netlink reports a local address or route change, and when
    the edge's `WatchPeers` shows the hub's endpoint moved, and signs it
    into the directory when they agree, so the edge never says where the
    hub is. An ask that found no agreed answer is made again a minute later,
    and the log says that the address is still unknown. Without one of these
    reasons nobody is asked;
  - publishes its directory to the edge when its members, roster, public
    address, log drain or a link's state changes, and re-signs it every two
    minutes so it never ages out;
  - waits at start until its interface has a WireGuard key, and says so once in
    the log. The kernel announces interfaces and no keys, so it reads the
    interface again at each netlink change of one; whoever makes the interface
    sets its key before bringing it up, as wg-quick, systemd-networkd and NixOS
    do. It reopens a
    `WatchPeers` stream that ended at once only when it handled messages and
    lasted at least 30 seconds, and otherwise when the link to the edge
    handshakes or moves, with a logged 30-second backstop;
  - serves `Hub.Deliver` and `Hub.Current` on the hub's island address, on a
    privileged port, so devices read the current roster from the hub and
    sign on top of it, and a removal reaches the hub whatever the edge does;
  - answers a re-pairing only with a proof, bound to both peers and to a time
    no more than 30 s old, under the pair's proof key, which it derives from
    its own WireGuard private key, read from the interface. It signs its
    answer with its directory key, so a member adopts only an answer that
    came from the hub;
  - goes back to the last key that carried a handshake when none follows a
    new one within three minutes, as members do, and never forgets that key
    while a newer one is unconfirmed, so a dropped, delayed or forged answer
    costs a few minutes, never the link. It counts as following a new key
    only a handshake it could not have made on the old one: for an answer the
    edge carries it starts the member's peer afresh on the new key, ending
    every session and handshake of the old one, and for an answer on the
    member's working link, which must keep that session, it sets the key in
    place and counts only a handshake later than the one it held then. It
    changes WireGuard one call at a time, so a peer it starts afresh never
    undoes a removal or a route its reconcile made meanwhile;
  - takes pair offers from members over their working link first
    (`Hub.Pair`), so the edge carries a re-pairing only when that link is
    down, and knows an offer by a digest of its encapsulation key, so a
    replay through the edge is ignored;
  - keeps pair keys, the last confirmed keys and every unconfirmed change
    on disk, readable by root only, and restores them and its members from
    its own roster when it starts, so neither a crash nor a reboot leaves a
    link waiting on the edge;
  - caps what it accepts from the edge at 4 MiB a message, after
    decompression, and runs within 512 MiB;
  - serves `Hub.Directory` to members and to the machines it declares,
    except the edge, keeping each caller's local candidates for five
    minutes and signing them into the directory it answers with;
  - serves `Hub.WatchDirectory` to the same callers, the same directory as a
    stream: signed and sent at once, then again the moment anything in it
    changes for that caller (a partner's endpoint or candidates, a link alive
    or silent, the roster's version, its own public address, the services,
    the log drain), and every 20 s whether or not anything changed, so a
    quiet stream means home is gone and no directory ages out. A change to a
    member the caller may not pair with (a limited member's, below) is no
    news to it. The caller's candidates are kept while its stream is open;
    a caller opens the stream again, with its new candidates, on every
    network event. `Hub.Directory` stays for the command line and for apps
    that predate the stream;
  - reads the log drain's public keys once, when it starts. The drain's unit
    makes them before it runs (`island-agent drain-keys`) and the agent's
    starts after it, so they are always there, and they never change;
  - signs the log drain (`services.island.agent.drain`), its address and its
    X25519 and ML-KEM keys, into every directory, the one the edge relays
    included, so a device that cannot reach home still learns where its logs
    go, and keeps a
    file of the members' public keys and names for it. The drain is its own
    unit with its own user, on 127.0.0.1, its public keys readable by the agent and its private keys by itself alone, which the host serves at the
    drain's address: it opens a batch only under a member's key, labels the
    lines with that member's name, keeps each line's own time (lines older
    than six days, which the log store refuses, are dropped, and a time
    ahead of the drain's clock is taken as now) and hands them to Loki. A
    batch the log store does not take is answered `Unavailable`, so the app
    sends it again;
  - signs the island's services (`services.island.agent.services`: each the
    island address of the member or machine serving it, a name and a URL, in
    order) into the directory it serves itself, never into the one the edge
    relays. A limited member (below) is told only of the services that name
    it; the agent knows the limited members from
    `services.island.agent.limited`, the same names and addresses the
    coordinator declares.
- NixOS modules, `nixos/module.nix`, for the coordinator on the edge and the
  agent on the hub. Settings: interface name, hub public key, listen addresses,
  the island subnet, the machines' addresses. The deployment's own
  configuration supplies them.

## How the backend is written

1. **A module is one idea**, and its first lines say it in the words of the
   protocol. Then come its types, then what can be done with them, then its
   private helpers. A type with rules of its own has its own module.
2. **Meaning has a type.** Keys, codes, addresses, versions and endpoints are
   never a bare `String` or `Int`, and a value that breaks a rule cannot be made.
   The field of an opaque type has a name when the module reads it more than once.
3. **Names follow the library.** What reads text and may refuse is `parse`; a
   plain conversion says what it gives, `tokenOf(code)`. A function is never named
   like a parameter beside it. An empty collection is `Empty.empty()`.
4. **A secret has no `Show`.** Printing one does not compile.
5. **A failure says what the caller can act on**, and no more. Where the protocol
   makes every refusal the same, the result is an `Option`.
6. **A rule is a pure function** from the old state to the new, in the shape
   `State.modify` takes: `(result, next)`.
7. **An effect is small and named for the domain.** Its handler is the only place
   that touches the world.
8. **Say it plainly.** Match on an `Option` when both cases say something. When
   `None` means nothing, `None`, a default, a failure or `False`, use
   `Foldable.forEach`, `Functor.map` or `Monad.flatMap`, `getOr`, `orFail`,
   `Foldable.any`. Where that would need a lambda inside a lambda, match, and so
   does a function that calls itself for `Some`. Compare what identifies a thing, not the
   whole of it. Several values that belong together are a record.
9. **No layer that only passes on**, no option nobody uses.
10. **Tests are the rules, one each**, named as sentences, through the public
    functions. A property where a rule covers many values; exact bytes only for
    the protocol's vectors.

## Shape

Every long-running program has the same three parts. The coordinator is the first
(`Island/Coordinator/`). Paths in these sections are those in `backend/`.

- **The core** is one function, `step`: from the state, the moment and an event to
  the next state and what the callers are told. It asks for what it cannot know,
  such as an unguessable number or the operator's file, through small effects that a
  test answers.
- **One owner task** holds the state. It takes one event after the other and runs
  `step`. **The state is the truth**: what to write to disk and what to change in
  WireGuard is the difference between the state before and after, worked out in one
  place for each. Only then does anybody get an answer, so what a reply promises is
  on disk and in the kernel.
- **Sources** are tasks that only send events: the calls, netlink, logind, file
  changes.
- **Work that takes long** runs beside the owner, a call to another machine or
  `ssh-keygen`. It is begun in the core with what the owner does with its result:
  `Beside.begin(duty, () -> Outside.publish(...), (outcome, now) -> ...)`. So a call
  and what follows from its answer stand in one place, and a test answers for the
  others (`Island/Home/Beside.kelp`, `Island/Member/Beside.kelp`).

**An event may be a function.** What happens to home, a member or a machine besides a
call is a `Turn`, what the owner does about it. Three rules keep that honest:

- Only `step` runs a turn, so what follows goes to the disk and the kernel first, as
  for any event.
- The function gets the answer and reads the rest from the state of that moment. What
  has to be as it was when the work began, such as a key, it compares.
- Each piece of work has a name, its duty, and goes once at a time. The duties are the
  list of what a program has others do. At home a duty under way is left to end; on a
  device, which may have slept, the new work ends the old.

**Time is an event too.** WireGuard announces nothing about handshakes, so its
interface is read once a second, and everything that waits for a moment is looked at
then. Nothing else keeps a clock.

A call from outside is an event with a ticket, answered to that ticket, now or
later; a stream is a ticket that gets several messages, the next only once its
caller took the last. So nobody waits for a slow caller, and a slow one gets the
state of now and not every one in between. **The methods of the protocol are one
table**: the message types, who may call, and the function that answers.

What every server needs is written once: `Island.Calls` (tickets and what comes back
to them), `Island.Methods` (the table), `Island.Streams` (what an audience was last
shown, and when it hears again), `Island.Serving` (the owner task, the calls around it,
the sources, and the look once a second) and `Island.Interface` (WireGuard in line with
the state, and nobody told that all is well when it is not). A server brings its state, its `step`, who its callers
are, and how the disk and the kernel follow the state.

`Linux/` has the modules that need Linux to compile, because they use `Lib.Network` or
`Lib.Firewall`. Everything in `Island/` compiles and is tested on a Mac as well.

Nothing else is shared, so there are no locks, no retry loops and no "changed"
flags. Tests send events and compare states; time is an argument.

## Commands

A command is a function around the pure rules, and a line of the program's own. What
it does to the world goes through small effects: `Operator` says and asks, `Rosters`
and `Enrolment` are the calls to home and to the edge, `Commands` runs `ssh-keygen` and
`systemctl`. So a test plays the operator with a list of answers, and home with the
real rules.

- **The command line is a type** (`Lib.Flags`). Reading it gives a value,
  `CommandLine.Request`, and nothing happens before the whole line is understood. Where
  every option reads by itself, that value is what the command takes. What both
  `install`s are told is one type inside theirs (`ServerOptions`).
- **`install` writes the type that `run` reads** (`Config.Written`), so the two cannot
  drift apart.
- **SSH is in two halves.** Home's owner decides about a certificate and enters it in
  the ledger (`Island.Ssh.Certifying`, pure); a worker has `ssh-keygen` sign it
  (`Island.Ssh.Authority`). A machine keeps its own certificates in rounds
  (`Island.Ssh.Machine`).

## Programs

| Program | State | Events | What follows |
|---|---|---|---|
| `island-coordinator`, on the edge | members and their link keys, invitations, rosters, proposal, offers, rotations, attempts per source, last readings, open streams | a call, a WireGuard reading, a stream closed | store, set or remove a peer, send, reply, log |
| `island-agent`, on the hub | roster history, members, pair keys (confirmed, pending), reported candidates, public address, edge link, open streams, SSH ledger | a call, a message or the end of `WatchPeers`, a reading, a network change, an address answer, drain keys changed | save, set, remove or restart a peer, call the edge, ask the address services, sign and send, reply, log |
| `island follow`, `island machine` | roster, neighbours (key, ladder, trial), links to home and the edge, streams | a directory, a members message, a reading, a network change, a wake, a call answered or failed | set a peer, route or endpoint, open a stream, pair, rotate, rejoin, log |
| `island tunneld`, the desktop helper | the tunnel as last applied, its interface and links, whose resolvers are used, the work under way, watchers, last error | a request, some seconds passed, a network change, a wake, an endpoint found, a confirmation, work done | configure, filter, DNS, reply, news, log |
| `island` commands | none | none | read, sign, deliver, print |

`follow` and `machine` are one core with two configurations: a machine has no
link to the edge, and its link to home is its operator's.

**Effects of their own:** `Callers` (what a caller is told), `Jobs` (work that begins
beside), `Outside` (everybody whom a program asks), `Signatures` (what takes a key of the
program's own), `Deployment` (the operator's file), `System` and `Files` (the desktop
helper's network and disk). `WireGuard`, `Sqlite`, `Http`, `Calls`, `CallStreams`, `Commands`,
`Clock`, `Random` and `Log` are the library's. Every key, nonce and code comes from `Random`,
which each program handles once, in `main`, with the system's secure source.

## The chains of events

Those of `docs/reactive.md`, and what does the work here.

| Chain | Here |
|---|---|
| A device wakes or changes network | one event; `step` begins rejoining, pairing and the streams anew, each result a turn ("Waking", below) |
| `Enrolment.Rejoin` | a call; the proof and the replay rule are pure |
| `WatchDirectory` | the state keeps what each stream was last shown; `step` sends where that differs, or where 20 s have passed |
| The roster changes | the directory names a newer version: one action reads the history |
| A link goes silent or comes back | the sampler's transitions, a pure function of two readings |
| Home's public address | news from the edge or netlink: ask both services, sign when they agree |
| A machine's routes | worked out in `step`, changed only where they differ |
| Backstops, the pairing ladder, key freshness | moments in the state, looked at once a second, each backstop logged when it fires |

### Waking

A member that slept is whole again within five seconds: its links to the edge and to
home have a handshake, and home answers.

- **What a wake is.** logind says so on the system bus. Where there is none, as in a
  container or a machine that was paused, the device sees it by itself: it looks at its
  WireGuard once a second, and a look that comes more than ten seconds after the one
  before, or before it, says that the device slept or that its clock was set. That
  costs up to a second. A clock that is set by more than ten seconds starts the chain
  too, which does no harm.
- **Both at once.** Two signs within five seconds are one wake. When the look came first,
  logind's word starts the two links once more and leaves the calls alone. A machine
  test was whole only after 6.4 s without it: the look saw the wake before the
  kernel had finished going to sleep. Linux then ended the new sessions, and begins no
  handshake within five seconds of the last.
- **The chain.** At once: the link to home starts afresh on its key, or on the one
  before when no handshake ever followed that key; the edge is asked to rejoin; home's
  directory is opened. The edge's stream waits for the rejoin, since it comes over that
  link.
- **A new key comes last.** Home is asked for one five seconds later, when the link has
  settled. An offer that home takes while the link starts once
  more loses its answer: then home is on the new key and the member on the old one, and
  no handshake succeeds. It happened in two machine tests out of six, for more than five
  seconds. A link that has no handshake after a second may be in that state, so it is
  paired through the edge right then. Not so when its key was only just agreed: that one
  is the same at both ends, and another would end the handshakes on it.
- **What a restarted peer keeps** is what the kernel has at that moment, read again for
  it. The last look may be from before the directory said where home is.
- **A lost packet.** WireGuard repeats a handshake that got lost after five seconds,
  which alone breaks the promise. So a link that was started afresh and has no
  handshake a second later is started again, three times at the most, and is
  WireGuard's own affair after that. Two lost packets on each link still leave the
  device whole in time (`aMemberThatSleptIsWholeWithinFiveSeconds`). The price: on a
  network where a handshake takes longer than a second, the first three are wasted.

## Who may ask the desktop helper what

`island tunneld` is the one program of a desktop that may change its network, and it
holds the keys. What it is asked is judged by who asks, and the kernel says who that
is, for each connection.

| Rule | Where it is kept | What tests it |
|---|---|---|
| Only root and the group `island` reach it | the socket, `0660` and root's, moved to its place when it has both, or `0600` when the machine has no such group; its folder, `0750` | the machine test; `Lib.LocalSocket`'s |
| Whose request it is comes from the kernel, never from the request | `Server._connected` | the machine test |
| One user's keys, secrets, log, links and choice are nobody else's | every file and exchange has the user's number in its name | `StepTest`: secrets, exchanges, links and log, choice |
| Its files are root's alone | `Folder`, `0600` and `0700` | `FolderTest`, the machine test |
| No key of the app's leads out of its folder | the file's name is the key in digits | `StepTest.noKeyLeadsOutOfItsUsersFolder` |
| A lock key never leaves it, and signs only what its owner confirmed for the reason shown, each time | `Keys.sign` asks, `Keys.signConfirmed` signs; polkit's `auth_self`, for the process that connected | `StepTest`, `ServerTest`, `InstallTest`, the machine test |
| A recovery phrase signs without a question: the words are the authority | `Keys.signWith` | `StepTest`, the machine test |
| No default route, and no tunnel without the filter against the edge | `TunnelConfig`, `Tunnels.apply`; the filter is in place before the interface | `StepTest`, the machine test |
| Off means off, for that user and across a restart | `Tunnels.start`, `Tunnels.proceed`; a choice that does not read counts as off | `StepTest`, the machine test |
| A message has 8 MiB at most, and 64 connections are open at once | `Message.lengthIn`, `Lib.LocalSocket` | `MessageTest`, `ServerTest` |
| It may change the network and nothing else | the unit: `CAP_NET_ADMIN` alone, no new privileges | `InstallTest` |

The tunnel itself is the machine's: any user of the group may replace it, take it down
and read its state, the age of its handshakes and why it did not start.

### Limits of the desktop helper

Open to a ruling.

- What it applied is known only while it runs. When it is started again with no app
  there, the interface stays as it was, with its neighbours and its resolver, until an
  app applies its configuration. Keeping the configuration on disk would close that, and
  would put the tunnel's private key there.
- Any user of the group may replace or take down the tunnel of another, and one that
  opens 64 connections keeps the others waiting.

## Libraries

Each is wrapped once as `Lib.*`, with Kelp types only.

| Wrapper | Go package | Instead of | Why |
|---|---|---|---|
| `Key`, `X25519`, `Ed25519`, `MlKem`, `MlDsa`, `Hash` | `crypto/...` | circl for all | the standard library, where it can |
| `Key`, derivation | `x/crypto/hkdf` | `crypto/hkdf` | the standard one takes its info as text, and ours is keys |
| `Sealing` | `x/crypto/chacha20poly1305` | `crypto/hpke` | the protocol fixes the construction |
| `MlKem` and `MlDsa`, private keys on disk | `cloudflare/circl` | converting the files | below |
| `Ip`, `Hex`, `Base64`, `Query` | `net/netip`, `encoding/...`, `net/url` | | the standard library |
| `Protobuf` | `google.golang.org/protobuf`, `protowire` | `protoc-gen-go` structs | `protoc-gen-kelp` writes Kelp types with the field numbers, and derivation does the rest; no conversion code |
| `Rpc` | `connectrpc.com/connect` | `grpc-go` | serves gRPC, gRPC-Web and Connect on `net/http`, as the apps need |
| `Sqlite` | `modernc.org/sqlite` | `mattn/go-sqlite3` | no C, so one static binary |
| `WireGuard` | `wgctrl` | the `wg` tool | WireGuard's own; last changed December 2024 |
| `Network` | `vishvananda/netlink` | `mdlayher/netlink` | links, addresses, routes and their changes, ready made |
| `Firewall`, `PacketRules` | `google/nftables` | the `nft` tool | no process, atomic batches; the rules are values, for the kernel or for one packet |
| `Bip39` | `cosmos/go-bip39` | `tyler-smith/go-bip39` | the original repository is gone |
| `Ssh` | `x/crypto/ssh` | our parser | reads keys and certificates; `ssh-keygen` still signs, as the protocol says |
| `Flags` | `spf13/pflag` | `kong`, `cobra` | needs no struct tags |
| `DBus` | `godbus/dbus` | `busctl`, `resolvectl`, `pkcheck` | the desktop helper asks resolved and polkit, and hears logind |
| `LocalSocket` | `tailscale/peercred` | `Lib.Rpc` | the desktop app speaks JSON, and the kernel says who it is |
| `Qr` | `rsc.io/qr` | `skip2/go-qrcode` | small |

**Old key files.** OpenSSL wrote the edge's ML-KEM key (2,400 bytes) and the
ML-DSA signing keys (4,032 bytes) in expanded form. Go's packages take only
seeds, which cannot be recovered from it. circl has the expanded form, so
existing keys keep working and going back stays possible. Tried with OpenSSL
3.5.9: circl reads its files and writes them back byte for byte, and OpenSSL uses
keys circl made. Keys that live only in memory use the standard library.

## Secrets in memory

Private and shared keys are opaque, without `Show`. Their bytes leave only as a
`Secret`, so `expose` marks each such place: writing a key file, and handing a key
to the kernel. Generation, encapsulation, derivation and signing run inside
Go 1.27's `runtime/secret` where the build turns it on
(`GOEXPERIMENT=runtimesecret`, Linux on x86-64 and ARM); without it the same code
runs without erasure. A handle is dropped as soon as the protocol allows; a
replaced pre-shared key matters most. The units get no core dumps and no swap
(`LimitCORE=0`, `MemorySwapMax=0`).

What someone holding an image of the memory gets:

| | island | wireguard-go |
|---|---|---|
| Keys in use: WireGuard, link bases, ML-KEM, signing, current pre-shared keys and the fallback | yes | yes, its own |
| One-time ML-KEM keys and shared secrets after use | erased at a garbage collection, which Go forces every two minutes | zeroed in places; its source calls this "mostly impossible in Go at the moment" |
| Replaced pre-shared keys | the same erasure, for copies made inside the wrapper | as above |

Not covered: SQLite's page cache, disk blocks of replaced files,
and private keys the app sends the desktop helper as text. Whoever reads the
live process gets the keys in use, as with any WireGuard.

## The Go inside the apps

The edge filter and the DNS divert run inside wireguard-go, per packet, on its
buffers. Two things are needed.

**One rule, said twice.** The rules are data (`Island.EdgeFilter`, in the types of
`Lib.PacketRules`): of the packets from or to the edge, only these pass. The desktop
helper gives them to nftables. Asking them about every packet of a phone is
too slow, 240 to 400 ns a packet in a development build, so `Island/Apps/Filter.kelp`
writes the decision out. That is a second copy of a rule of security: who changes one
changes both, and `Island/Apps/FilterTest.kelp` holds them to each other on random
packets, with fragments, headers of a wrong length, damaged bytes and packets cut
short. The one difference is what a damaged packet is. The rules go by the length
that a packet gives itself, as the kernel does; the filter goes by the length it has,
as today's Go does, and lets no packet from or to the edge pass whose TCP header is
not whole.

**A Kelp library** is the handler of an effect, and the operations of the effect are
what Go calls:

```
effect Tunnel {
  Device guard(Device device),
  Bool setEdge(String address),
  Bool setDns(String resolver, String servers)
}
```

Go sees an ordinary package with `Guard`, `SetEdge` and `SetDns`; `Island/Apps/_go/edge.go`
puts it in the place of today's `edge.go` and `dns.go`. What the operations share is
kept by `runState` around the handler, for as long as the process lives. The files that
export to C and Swift, and the JNI file, stay as they are.

`backend/Differential/Apps/build.sh` puts the library beside today's Go. Today's eleven tests
pass against it, and on 3,000,000 random packets both decide alike.

A packet of 1280 bytes, M-series Mac, in ns. The device of the
benchmark is in every number; reading from it copies the packet. Nothing allocates.

| Packet | Device alone | Today's Go | Kelp |
|---|---|---|---|
| to the edge | 19 | 28 | 75 |
| to others | 19 | 28 | 72 |
| from the edge | 2 | 6 | 30 |
| from others | 2 | 5 | 26 |

At 100,000 packets a second that is 2 to 5 ms of each second more than today. A
program with nothing but the library holds 223 KiB of heap, with today's Go 206, and
is 1.7 MiB larger.

## The app (`mobile/`, Flutter: Android, macOS and Linux)

- One Flutter app for Android, macOS and Linux, with the same screens on all
  three:
  - home: connected to home or not, any error in plain words with its
    technical text, and every machine and device on the island in one list:
    this device, home, the edge, the machines from the network descriptor
    (named by their optional `name`, the edge by `edgeName`, home by the name
    its directory signs, or Home without one) and every member. Under a row
    whose address serves services, their names in one wrapped line in the
    accent colour, in the hub's order: a tap opens the URL in the browser, a
    long press copies it. Every row's grey line starts with one word saying
    what it is: `Device` for this device and every member, `Hub` for home,
    `Edge` for the edge, `Server` for each machine from the network
    descriptor; then, after ` · `, the facts below (`Device · On`,
    `Hub · Direct · 3 s ago`, `Server · Via home`). Nothing else marks the
    kind: no icon, colour or heading. Every row shows its island address
    and the same three facts: the
    route (Direct, Direct, control only for the edge, or Via home), the
    address used (marked "(local)" for a private one), and the last answer,
    or, without a direct link, the plain reason ("no address outside home",
    "direct to <address> not answering"). The reason names a local address
    only while the device is on that address's subnet; off it, the row reads
    just `Via home` and when home last heard from the device. Nothing hides
    behind a tap;
  - a member or machine reached through home says when home last heard
    from it, from the hub's own signed directory: `Via home · heard 20 s
    ago` while that handshake is at most 180 seconds old, and `Offline since
    14:05` (with the date when not today) after. 180 seconds is WireGuard's
    reject-after time: a live peer keeps a 25-second keepalive and
    handshakes again every two minutes, so its last handshake is never
    older than that, and past it no session with home can carry a packet.
    While home itself is silent the rows keep their old reasons, since then
    nothing tells a gone member from a gone home;
  - opening the app shows the last status the tunnel's task saved and asks it
    for a fresh one, again whenever the app comes back to the foreground;
  - turn on and turn off;
  - **Add a device**, for full members: the QR code, its four digits and
    Copy invite;
  - **Join**: scan or paste an invitation, or four digits on a device that
    knows the island;
  - **Your devices**, for full members: join requests, renaming, removal,
    which devices can approve, and the recovery phrase.
- **The tunnel uses WireGuard's maintained libraries, in thin native code
  behind a platform channel:**
  - Android: wireguard-android's tunnel library (`GoBackend`) behind
    `VpnService`, in Kotlin. `GoBackend` only protects its two UDP sockets
    from the tunnel, so unbound they follow the system's default network;
    the plugin binds them instead, on every start, every apply and every
    network callback that changes the choice: a validated network with a
    direct route to a peer's endpoint first (home's Wi-Fi while home's
    endpoint is on it, even when the system prefers mobile data), otherwise
    the best network, validated and then unmetered. Each binding is logged
    with its reason.
  - macOS: WireGuardKit in a Network Extension packet tunnel, in Swift,
    shipped as a system extension inside the app
    (the app's identifier with `.tunnel.system`, by default
    `org.purplenoodlesoop.island.tunnel.system`). The app activates it with
    `OSSystemExtensionRequest` and shows each step: waiting for the owner's
    approval (with a button to System Settings), activating, or failed with
    the reason. The extension runs as root, so the app hands it the
    configuration and the edge's address when it starts the tunnel and on
    every apply, and the extension keeps its own root-only copy for starts
    the system makes. An app that still has the earlier app-extension VPN
    configuration removes it and makes the new one; keys, membership, lock
    key and descriptor stay in the same keychain groups.
  - Linux: the kernel's WireGuard, set up through netlink by `island
    tunneld`, a root helper the app reaches on `/run/island/tunnel.sock`
    (root:island, 0660) with length-prefixed JSON named after the channel's
    methods. It also does the app's X25519, ML-KEM and lock-key work, and
    hands DNS to systemd-resolved for every domain. Only members of the
    group `island` reach it; `island tunneld install` sets it up as a
    hardened unit with `CAP_NET_ADMIN` alone. A `watch` call turns the
    connection into the helper's events, the ones the other platforms push
    on `island/events`: the tunnel's state at once and whenever it changes
    (`state`), the current handshake of each link at once and every new
    handshake or link going silent (`link`, in Unix seconds, which the app
    turns into milliseconds; to the tunnel's owner only, from
    the helper's one WireGuard sampler, every five seconds), `wake` when
    logind sends `PrepareForSleep(false)` or netlink reports a real link or address
    change on any interface but the tunnel's own, and each line the helper
    writes to that user's log (`log`). A network change also has the helper
    look at the tunnel at once and try a failed start again now; otherwise a
    failed start is tried again once a minute later, logged, with no ladder.
    Only real changes count, as for the command-line member. An app
    holding a watching connection counts as speaking to the helper.

  Nothing of WireGuard is reimplemented.
- **The push:**
  - While connected, the app holds the `WatchMembers` stream: in a foreground
    service on Android; in the app itself on macOS and Linux, so there
    rotation, pairing and directory updates pause while the app is quit, and
    the tunnel keeps its last keys and endpoints.
  - From each verified directory it takes the hub's endpoint and its
    neighbours' endpoints, and peers directly only with neighbours a directory
    younger than five minutes lists. Whenever a directory shows a newer
    roster, or home's own directory another version than the one it holds,
    it reads the roster from the hub itself; there is no periodic read.
    While it cannot reach the hub, as before it is approved, or when the hub
    does not answer, it reads the history from the edge instead and verifies
    it link by link from what it holds, or from its pins.
  - It reopens the stream when the network changes, and when it broke, also
    on a rejoin or the edge link coming alive, with one backstop reopen a
    minute after it broke. When the stream that reopen made breaks before
    it delivers anything, the app waits for one of those events; a stream
    that delivered a message has finished its chain, so its next break arms
    the backstop again.
  - It holds home's directory stream (`Hub.WatchDirectory`) with its local
    candidates, opened when the tunnel starts or the device is approved and
    again on every network event, and when home's link comes back. Each
    directory it pushes is taken at once. The stream speaks every 20 s, so a
    minute without a word opens it again. Against a hub that does not offer
    the stream (one before 0.3) the app says so and waits for one that does.
- **On events.** The app acts when something happens, never on a clock but
  the ones `docs/reactive.md` keeps: the two-minute rotation and pairing,
  the directory stream's liveness, the retry ladder of a failed pairing
  with home (above, **Pairs**), and one backstop per chain. A backstop
  fires once: when what it tried fails again, the chain waits for its next
  event, which may arm one backstop again; a backstop never arms another,
  so a chain that keeps failing with no event is quiet after one try.
  - **The wake chain.** When the tunnel starts, the device wakes or its
    network changes, the app at once and in this order rejoins the edge,
    pairs with home, reopens home's directory stream with its new
    candidates and ships its logs. A step that fails waits for the next
    event; the later steps run anyway. The tunnel starting includes one the
    system started rather than the app: the system reporting it connected
    after anything else, or connected when the app first reads it (an
    upgrade that replaced the extension brings it back on the keys it was
    saved with).
  - **Link transitions.** A link is alive while its last handshake is
    younger than 180 seconds. When home's link goes silent the app pairs
    with home at once; when the edge's does, it rejoins at once; when
    home's comes back, it reopens the directory stream.
  - **The tunnel's pushes.** The tunnel tells the app what it sees on the
    `island/events` channel (`TunnelEvent`): its state (`state`), a
    peer's latest handshake whenever it changes and when it passes 180
    seconds (`link`, the public key and the handshake in Unix
    milliseconds), a wake (`wake`) and each log line it writes (`log`). A
    tunnel that the system brings up while island is off is noticed that way
    too, and taken down. The app reads the state, the handshakes and the
    running configuration itself only once, when it begins to listen or to
    follow, and never on a timer.
    On Linux the app reads these from the helper's `watch` connection on
    `/run/island/tunnel.sock`. The events are the
    frames after the `watching` reply, each decoded as a `TunnelEvent`; the
    helper sends a link's handshake in Unix seconds and the app turns it
    into milliseconds (0 stays 0); an unknown frame is skipped. Cancelling
    closes the connection. When the connection ends or fails (the helper
    restarted), the app connects again after five seconds, and after twice as
    long each further time that it hears nothing, up to a minute; the helper
    sends the state and every link at once on a new watch, so nothing is
    missed.
    On macOS the plugin pushes: the tunnel's state from
    `NEVPNStatusDidChange`, the Mac's wake from
    `NSWorkspace.didWakeNotification`, and what the extension sees through
    one `events` request the app keeps open at it, which the extension
    answers the moment it has a push and otherwise empty after 20 s (the
    stream's liveness), so the app asks again; one request is held at a time,
    a new one answering the old empty. A held request counts as the app speaking until
    it is answered, across a sleep too, so a Mac waking after a long sleep
    keeps its neighbours. When the running extension does not answer that
    request (it went away, or is one from before the app was updated), the
    plugin says so in the log and asks again after two seconds, then after
    twice as long each time up to a minute, and at once when the tunnel's
    state changes. The extension's one sampler reads its handshakes every five
    seconds and pushes only what changed; its log file is watched with a
    dispatch source and each new line is pushed. Nothing on macOS waits on a
    timer for the tunnel's state: a start or a stop waits for the system's
    state push, with a logged backstop of 10 s and 5 s.
    On Android the plugin pushes the
    tunnel's state from `GoBackend`'s state callback, which runs on every
    start and stop and when the system revokes or destroys the VPN service;
    each link from the plugin's one WireGuard sampler, which reads
    `GoBackend`'s handshakes every five seconds and publishes only the
    transitions of the core's sampler (a new handshake, alive, silent after
    180 seconds, forgotten), a new handshake and a silence each as a `link`;
    a direct neighbour that leaves something unanswered for 15 seconds as
    `unanswered`, which the Mac's sampler pushes too (`Unanswered`, a function
    of the bytes that came and went, on a clock that stands still in sleep);
    and every line the plugin itself logs (not the app's own lines, which
    the app already knows). A new listener gets the state and every link the
    sampler holds at once, and each engine the plugin is attached to (the
    app's and the foreground task's) listens with its own. A peer the
    tunnel no longer has, and a peer whose handshake WireGuard reset to none
    between two readings (removed and added again in place, as an apply
    does when an endpoint changes), is pushed as a `link` with handshake 0,
    so the app never keeps a handshake the tunnel forgot; such a push is no
    `silent`, and a peer added again still has its 180 seconds before the
    sampler calls it silent. The network reaches the app as
    before, from the connectivity callbacks on `island/network`.
- **The screen never freezes.** The UI thread only draws and passes events
  on; with nothing happening, on any screen (Your devices included), the app
  does no work and makes no calls beyond the clocks `docs/reactive.md` keeps,
  and idles near 0% of a core.
  - Checking a signature (Ed25519 and ML-DSA, for a roster, a proposal, a
    directory or a pairing offer) runs off the UI thread on every platform:
    on macOS on a background queue (not the lock queue, which waits on Touch
    ID), its answer handed back on the main thread, as Android already does
    and Linux's helper does.
  - Reading the log to ship it (finding the unsent lines and cutting them
    into batches) runs in a background isolate and takes time linear in the
    log's length: a few megabytes of log never hold the screen.
  - What was checked is not checked again: a signed roster, proposal or
    directory whose bytes the app already checked, against the same trusted
    roster and descriptor, gives the same answer from that check. Hearing
    the roster the app already holds changes nothing and starts nothing.
  - A store acts on another's change only when its value really changed; an
    equal value wakes nothing, so no two stores, the members listing, the
    proposal check and the trusted roster included, can set each other off
    in a loop.
- **A quit app on macOS or Linux.** The tunnel (on Linux, the helper) drops
  its direct neighbours when the app
  has not spoken to it for five minutes, so a removal cannot be outlived by a
  stale peer; traffic to them goes through the hub.
- **Inbound from the edge.** The tunnel drops every packet from the edge's
  island address except TCP replies from its gRPC port, so the edge cannot
  open a connection into a device.
- **DNS follows home's link, inside the tunnel.** While home's link is alive
  (a handshake within 180 seconds, WireGuard's reject-after time: past it no
  session with home can carry a packet) every name goes to the hub's island
  resolver, so its filtering applies. When home goes silent the tunnel itself
  hands names back to the network, so a device never loses the internet to an
  unreachable home; island names wait until home answers again. On macOS the
  extension sets its network settings again without DNS, routes and addresses
  unchanged; on Android, where DNS cannot change without rebuilding the VPN
  interface, the tunnel answers queries to home's resolver from the network's
  own resolvers instead; on Linux the helper hands the link's DNS to
  systemd-resolved while home is alive and reverts it when home goes silent.
  A tunnel starts with the network's DNS and takes home's at the first
  handshake.
- **Off means off.** The owner's on/off choice is kept on the device and is
  the only thing that starts a tunnel: rotation, pairing, directory updates
  and the watchdog only update a running tunnel, and a tunnel the system shows
  up while island is off is taken down. The home screen shows the tunnel as
  the system reports it, and says so plainly when that disagrees with the
  choice. While island is on, a tunnel stopped by anything but switching off is
  started again the moment the app learns it stopped, and while that keeps
  failing again on each network change, wake or change of the tunnel's
  state, with one backstop attempt a minute after a failure that no such
  event followed; a failed backstop attempt waits for the next event, each attempt
  logged with the system's reason; an apply that failed is retried the same
  way. The screen says "starting" only while an attempt is under way, and
  otherwise shows the error and when the backstop comes. On Linux
  the helper keeps each user's choice in `/var/lib/island-tunnel`, refuses
  to start a tunnel while it is off, and brings back an interface that went
  away on the same schedule itself, so it does with the app closed too.
- **The watchdog** is the link chains' backstop: a silent link is left to
  pairing (home) and rejoining (the edge), which run the moment it goes
  silent, and only when home or the edge has stayed silent for ten minutes
  after the tunnel came up does the app restart the tunnel, saying why in
  the log. On macOS the extension keeps the same one backstop itself, so it
  holds with the app quit: armed when home or the edge goes silent and
  disarmed when both are alive, it sets the whole tunnel again only if one
  of them is still silent ten minutes later, logged under `watchdog`, and
  arms again only when one of them goes silent anew. A peer the tunnel has
  just set again as a whole (by this backstop or any other whole update)
  is pending until its first handshake and never arms it, so with the edge
  down for an hour the tunnel is set again once, not every ten minutes.
- **Logs, never keys.** The macOS, Android and Linux apps log tunnel starts and
  stops with their
  reasons, DNS switches, every link's handshake age each minute and whenever
  a link goes silent or comes back, watchdog decisions, applies with what
  changed (counts and short public-key prefixes) and errors. macOS writes to
  the unified log (subsystem `org.purplenoodlesoop.island`, categories
  `tunnel`, `follow`, `watchdog`) and Android to logcat (tag `island`); both
  also keep a file of at most two 1 MB parts; on macOS the app and its
  extension each keep one in their app group container, and the app merges
  the extension's into its own when the log is read. On Linux the helper keeps that file for each
  user in `/var/lib/island-tunnel`, readable by root alone, and writes every
  line to its journal too.
- **Logs go home by themselves.** A line written to the log is an event:
  while island is on, two seconds after the last line of a burst, on every
  network event (the wake chain) and when it learns the drain, the app
  sends the lines its log has gained to the hub's log drain; a failed send
  goes again on the next of those, with one backstop try a minute later.
  The drain is at the address home's own directory signs (`log_drain`), or
  the edge's relayed directory when home cannot be reached, and the app
  keeps it, so it reaches
  the drain whether or not the tunnel is up. Each batch, at most 120 kB, is
  sealed as `ShipRequest` describes: ML-KEM-768 to the drain's key together
  with the X25519 agreement of the member's WireGuard key and the drain's, so
  only the drain opens it and only a member could have made it. The request
  does not name the member; the drain finds it by the key the batch opens
  under, so whatever carries the request learns neither who sent it nor what
  it says. The app keeps the time of the last line the drain took, and the
  lines at that very moment, and sends only what is newer, so a line goes
  once, after an outage too, as long as the log still holds it. Nothing on
  the screen: no button, no prompt.
- Works with Android's always-on VPN. On macOS the tunnel is started from the
  app; there are no on-demand rules.
- **Distribution:**
  - Android: built with Nix (`nix run .#apk`), signed with the
    release key when it is published, installed directly.
  - macOS: built on a Mac. `nix run .#macos-app` signs for development on
    the team's registered Macs; `nix run .#macos-release` makes
    `island-macos.dmg` for anyone, Developer ID signed with the hardened
    runtime, notarized and stapled. The Mac app is not built in CI.
  - Linux: one self-extracting file from `nix run .#linux-app`, the app with
    its libraries and the `island` CLI; `sudo island-linux tunneld install`
    sets up the helper, and NixOS uses `services.island.tunnel`. The app's
    secrets stay with the helper too, as root-only files per user in
    `/var/lib/island-tunnel`, so no desktop keyring is needed. The camera
    scanner is the plugin's own: GStreamer from `v4l2src` into zbar, with a
    live preview drawn as a Flutter texture.
  - No store for any of them.
- **Updates** come through molt, on Android and the Mac. What the app pins and
  what a hostile server can do about it is in molt's README; an island's edge has
  no part in it. While the app is open it holds one connection to a push service,
  which tells it of a release at once; nothing is asked at intervals. The
  connection does not go through the tunnel and names no device: the service sees
  the address that listens, as GitHub does when the file is downloaded. On
  Android 12 and later the update installs by itself once no screen of the app is
  open, and before that after a tap. The service that holds the tunnel listens
  too, since the app may not be opened for days; of the two one alone installs.
  Android then tells the new version that it is there, and the service starts and
  brings the tunnel up again unless the owner had turned it off. On the Mac it
  installs by itself once nobody has touched the Mac for ten minutes, or at once
  after a tap on "Relaunch to update". The app's successor ends the tunnel for a
  moment, and on the Mac it replaces the network extension too, so nothing is
  installed unasked while the connection moves, nor after a tap on the Mac: while
  it is turned on or off, while the tunnel or the extension starts, or within two
  minutes (after a tap ten seconds) of a change of the network, a wake, or a
  change of where home and the neighbours are reached. A connection that has been
  down unchanged for as long does not hold an update back, since the update may
  be what mends it. This holds before the download and is asked again before the
  app is replaced. The new app finds the switch as it was: when it was on, it
  asks macOS to activate its own extension in the place of the old one, as at
  every start, and starts the tunnel.

## SSH on machines and devices

### Machines (`services.island.ssh`, `island ssh run`)

`island ssh run` runs as root on every machine that takes part, the hub
included, dials the hub from a privileged source port and holds its stream
`Hub.WatchRevoked`, on which the hub tells the list the moment that another
one counts. When the stream breaks it is opened again after two seconds, and
after twice as long each further time, up to 15 seconds. The program does its
work at each list that says something new, at the first one of each stream,
and when one of its certificates is due; what failed is tried again after two
seconds and then ever longer, up to an hour. It

- keeps, in `/var/lib/island-ssh`, the KRL
  (`revoked.krl`), the authority (`authority.pub`), a known-hosts file
  with the island's `@cert-authority` line (`known_hosts`) and an ssh
  client configuration (`ssh_config`), each replaced only when it
  changes;
- when sshd runs here, has the host's ed25519 key certified
  (`host-cert.pub`) and renews it as above; a path unit reloads sshd when
  it changes;
- for each chosen local user, makes an ed25519 key in
  `/var/lib/island-ssh/users/<user>`, a root-owned directory the user
  cannot write in, the private key owned by the user and readable by them
  alone, and keeps a user certificate for it with the machine's name as
  principal. The system's ssh configuration includes `ssh_config`, which
  applies to the island's hosts alone (`Match host`): the user's key and
  certificate, the island's known hosts beside the system's, and the KRL
  as `RevokedHostKeys`. So `nix-daemon`'s remote builds and backup pullers
  SSH by certificate with nothing configured per host.

The module sets sshd's `TrustedUserCAKeys`, `HostCertificate`,
`RevokedKeys`, `AuthorizedPrincipalsFile` and `AuthorizedKeysFile none`.

**First boot.** sshd refuses every public key, certified or not, while the
file `RevokedKeys` names is missing or unreadable, so before sshd first
starts a oneshot (`island-ssh-revocations`) writes an empty KRL with
`ssh-keygen -k` when none is there, and never replaces one that is. The
other files are harmless when absent: without `host-cert.pub` sshd logs
that it cannot load the certificate and serves the plain host key, and
without `authority.pub` it trusts no certificate while every other method
works as configured. A machine whose hub is unreachable at boot therefore
runs sshd and takes whatever the host still configures, such as a
transition key, until `island ssh run` reaches the hub.

### Who may log in where

Authorization stays in each machine's own NixOS configuration. For every
local user, `services.island.ssh.access.<user>` lists the principals that
may log in as it, each with an optional forced command and source
patterns:

```nix
services.island.ssh.access.alice = [ { principal = "alice-laptop"; } ];
services.island.ssh.access.builder = [
  { principal = "gateway"; command = "nix-daemon --stdio"; }
];
```

They become `/etc/ssh/island-principals/<user>`, one line per entry,
`command="…",from="…" <principal>`, rendered at build time by the core
(`island ssh principals`), which refuses a principal outside
`[A-Za-z0-9._@-]`, a command with a control character or ending in a
backslash, and a pattern with a quote or comma, so a line always reads
back as written. A user with no entry accepts no certificate.

All options:

| Option | Default | |
|---|---|---|
| `services.island.ssh.enable` | `false` | run `island ssh` and, with sshd on, set its certificate options |
| `services.island.ssh.hub` | — | the hub's island address |
| `services.island.ssh.port` | `740` | the hub's port for `Hub` |
| `services.island.ssh.hostKey` | `/etc/ssh/ssh_host_ed25519_key` | the host key certified, when sshd runs |
| `services.island.ssh.users` | `[]` | local users given a certificate as this machine |
| `services.island.ssh.access.<user>` | `{}` | list of `{ principal; command ? null; from ? []; }` |
| `services.island.agent.name` | `null` | the hub's name, and so its principal |
| `services.island.agent.machines.*.name`, `services.island.agent.edge.name` | `null` | each machine's name, and so its principal |

### The Mac

The app keeps a key and its certificate in `~/.ssh/island/`, made with the
system's `ssh-keygen`, so the private key never passes through the app.
While island is on and the device approved, it reads `Hub.Revoked` and
renews the certificate as above whenever the roster changes (which is what
revokes), on approval, when the tunnel starts, on a wake and on a network
change. Between those only the certificate itself comes due, at half its
life, and an attempt that failed is made again after an hour. It keeps
`~/.ssh/island/config`: for the island's hosts (`Match host`), the key, the
certificate, `~/.ssh/known_hosts` with the island's `@cert-authority`
file beside it, and the KRL as `RevokedHostKeys`; then, for each machine
`Hub.Revoked` lists, `Host <name> <name>.<domain>` with `HostName` its
island address, every name before an address belonging to that address;
and last `Match all`. So no resolver is asked for a machine's name. It
puts one line, `Include ~/.ssh/island/config`, at the top of
`~/.ssh/config`; a configuration that is a link, as home-manager makes, is
left alone and the log says to add the line there. Then `ssh server` and
`ssh server.<domain>` just work for every machine, hub and edge included,
with nothing in the user's own configuration and no host key to confirm. The sandbox reaches `~/.ssh` through a home-relative
read-write exception, which a Developer ID build may carry.

### Android, through Termux

On Android the SSH client is Termux (`com.termux`, from F-Droid), and the
key lives there: the app never holds it. It drives Termux through
Termux's own `RUN_COMMAND` intent (`com.termux.RUN_COMMAND`, under the
permission `com.termux.permission.RUN_COMMAND`), running `bash` in Termux's
home with a result `PendingIntent` that hands back stdout, stderr and the
exit code, within thirty seconds or not at all:

1. It runs a script that makes `~/.ssh/island/id_ed25519` with
   `ssh-keygen` when it is missing and prints only the public key, then,
   when a certificate is there, the time it falls due and whether the KRL
   it holds lists it.
2. When the certificate is missing, at half its life, or revoked, it asks
   the hub for a user certificate for that public key, as the member,
   on `Hub.Certify` exactly as the Mac does, and reads `Hub.Revoked`.
3. It runs a second script with every file as a base64 argument, never
   through shared storage: `id_ed25519-cert.pub`, `known_hosts` with the
   island's `@cert-authority` line, `revoked.krl`, `renew-after` and
   `config`, the same `Match host` configuration as the Mac's. It puts
   `Include ~/.ssh/island/config` at the top of Termux's `~/.ssh/config`
   once, and leaves a configuration that is a link alone.

It does this when the app opens, on the same events as the Mac and with
the same two waits while island is on,
from the follow service that keeps the tunnel, with no prompt. The hub
answers only through the tunnel, so a scheduler waking the app while
island is off would have nothing to reach; the follow service runs exactly
while the hub can be reached.

What the owner does once on the phone:

- install Termux from F-Droid and, in it, `pkg install openssh`;
- set `allow-external-apps = true` in `~/.termux/termux.properties`;
- in Android's settings for island, allow "Run commands in Termux
  environment".

Until all three hold, the home screen shows one plain line naming the
first that is missing: Termux absent, the permission not granted, external
apps not allowed, or OpenSSH not installed.

## Tests

- **The protocol's vectors:** every value in its `vectors.json`, read from that
  file and compared byte for byte. A vector that no test knows fails.
- **The backend's rules:** each rule is a test named as a sentence, beside its
  module: a property where a rule covers many values, and a whole story for
  what a server promises, with its calls and its clock as arguments.
- **Security:** constant-time comparison in one function; file modes asserted;
  limits on every input (a message 256 KiB, headers 16 KiB, 256 connections, 16
  offers, 8 candidates); replay rules as properties; and what a hostile edge
  may try: missing or swapped carried bytes, altered roster bytes under the old
  signatures, a version linked to a stale one, and a return to the first.
- **State on disk:** tests read the database and the files as older versions wrote them, so an
  island that has run for years starts again on what it has.
- **Dart:** building a tunnel configuration from an `EnrolResponse` and from a
  `WatchHubResponse`, the enrolment screens' input rules (PIN, invitation as
  QR payload and as text), the descriptor's encoding and digest against the
  protocol's vector, the app's rules for new versions, a rebuilt pinned
  deployment that is offered and never taken, and the stored descriptor: a
  pinned build seeds it and leaves the membership alone, a later public build
  finds it. And idling: hearing the held roster again checks no signature, a
  waiting proposal re-listed unchanged is not checked again, and a long log is
  cut into the same batches off the UI isolate.
- **The Go inside the apps:** its own tests, and `backend/Differential/Apps`,
  which holds it to the same rules in Kelp on random packets.
- **A NixOS VM test with three nodes (edge, hub, member)** that changes the
  hub's address mid-test and asserts:
  - the member receives the new endpoint within seconds;
  - data keeps flowing directly between member and hub;
  - nothing but the gRPC port to the edge leaves the member towards it.

  This is the test that proves the design.
- **The same VM test enrols a member** with an invitation's code and then with
  its PIN. It checks that:
  - the hub agent adds the peer;
  - a revoked member is dropped from the hub and the edge;
  - five wrong PINs close the invitation; a QR invitation is never closed by
    them;
  - a machine with no pins of its own joins from the invitation's text alone
    and follows from the descriptor it saved, refuses a descriptor the edge
    altered, and gets nothing for a code that is not open;
  - the hub's own directory names the hub and lists every service to a
    member, and to a limited member only the service that names it.
- **The same VM test plays a hostile edge**: with its coordinator stopped the
  hub reboots, and the member must reach the hub and pair with it directly.
  A member whose key for the hub goes stale on its side alone, with the hub
  link silent, must pair again through the edge within a minute, with no
  refusal on the hub.
- **NixOS VM tests of one LAN** (`island-lan-direct-vm` and
  `island-lan-machine-vm`, which start the same LAN and run in parallel,
  the first for the members' own links, the second for the machine): two members and a
  machine taking part sit behind a NAT router, the hub and the edge outside
  it. The edge serves enrolment and the coordinator over TLS, and the
  members join with `island join <invitation>` alone, pinning the
  certificate from the descriptor the invitation names. The hub sees all three at the router's address; the members link
  directly through their local candidates, skipping an address both hold,
  and the machine links with a member the same way through its module
  option. With the local path blocked they fall back through home and link
  directly again once it opens; a member that starts again without its
  peers sends its neighbour, a member and the machine, through the hub
  within seconds and links directly with them again; a machine that stops
  leaves its neighbours and keeps its hub peer. Home also holds an address
  on the members' LAN; with a member's path to home's public endpoint
  blocked, home dials it on its LAN candidate and the member reaches home
  over the LAN. The island starts without the machine in its
  descriptor: the edge's configuration adds it, the coordinator offers it,
  one lock key's proposal changes nothing, the edge delivering that
  proposal to the hub, or with a forged second signature, is refused, and
  once a second lock key approves, the members, which joined from
  invitations alone, take the new version and link directly with the
  machine. Two lock keys then trust a recovery key; an edge that kept only
  the latest roster is handed the older ones by the hub, and a new member,
  joined from descriptor pins that predate the change and blocked from the
  hub's port, verifies the chain from the edge's history and is approved.
- **The NixOS VM test of two NATs** (`island-nat-direct-vm`): the LAN above
  plus a member behind a second NAT router, both routers dropping what
  nobody asked for, as home routers do. The hub sees that member and a LAN
  member each at its own router's address, and the two link directly on
  those public endpoints: both send handshakes to the other's, so each
  router lets the other's handshake in. A router that delivers an unasked
  handshake to itself instead keeps it in its connection table, and then
  sends the member's own handshake to that peer from another port. Once the
  second router maps every destination to a port of its own, the endpoint
  the hub saw leads nowhere for the other member, and the two fall back
  through home.
- **Dart, the chain:** a fresh device whose pins predate a change to the
  lock keys refuses the roster that admits it when heard alone, and is
  approved once it hears the chain from its pins.
- **Dart, SSH:** the Include goes first and once, and the Mac's configuration
  applies to island hosts alone.
- **The NixOS VM test of the standby** (`island-standby-vm`): two members behind
  NAT routers of their own, one of which gives every destination another port, so
  they have no direct link. Home is switched off without a word. The two then
  reach each other by name through the edge, replace their pair key there twice,
  the edge holds neither key and sees nothing of what a ping carries, and a
  stranger's datagram gets no answer. The coordinator is started again meanwhile.
  When home is back, both go through it again and the edge closes the ports.
- **Dart, the standby:** the same rules in the apps' plan: a door means nothing
  while home answers, the link outlives the last directory, and home's first
  handshake ends it.
- **The SSH VM test** (`island-ssh-vm`: edge, hub, a member and a machine
  with sshd): the hub makes the authority, root's alone; the machine
  takes its host certificate, with its name, `<name>.<domain>` and
  address, and sshd reloads with it; a member logs in by its roster name
  with strict host key checking and nothing to confirm, and only as the
  user that grants its principal; the hub's own root logs in as a user
  whose principal forces a command, and gets only that command; a key
  without a certificate is refused even from `authorized_keys`; a caller
  the hub does not know gets no certificate; a user on the machine who is
  not root is refused the machine's certificates and cannot bind a
  privileged port, while root through a privileged source port is
  certified, and a member's own user still gets the member's; a machine
  that cannot reach the hub at boot has an empty KRL before sshd starts,
  runs sshd without a host certificate and takes its transition key, and
  the empty KRL is never written over; and a
  member the roster removes is refused within seconds through the KRL,
  wherever its certificate is carried, while the machines' own logins
  keep working.
- **The Linux helper's VM test** (`island-tunneld-vm`): a user of the group
  `island` applies a configuration and reaches the hub; handshakes, the
  running digest and the resolver come back; the edge filter lets the
  member reach only the edge's service port and lets the edge open nothing
  on the member; lock keys sign only when polkit says yes for that reason;
  seeds sign without polkit; a silent app loses its neighbours; a watching
  connection gets the tunnel's state, the hub's link, a `wake` for a new
  network interface and none for the tunnel's own, the helper's log lines,
  and `connecting` then `connected` when the interface goes away and comes
  back.
- **The log drain's VM test** (`island-drain-vm`): a member's sealed lines
  reach a real log store under its name, nobody else's do, and lines that the
  store did not take are told to the member. Only the apps ship logs, so
  `Trial.ShipLogs` does it here as they do.
- **The bundles' VM test** (`island-bundle-vm`): the released files bring up an
  edge, home, a member and the desktop helper on machines without the module.
- **Many times over.** The machine tests measure times: a test that passed once is not yet a
  test that passes. The workflow `Machines` runs them every night with the programs that a host
  gets, on the real clock, and repeats one as often as asked.
- **A clock that runs fast** (`nix/fast-clock.nix`): WireGuard gives a silent link up after three
  minutes, in the kernel. In the checks of a push the tests that wait for it have machines that are
  told that their processor counts slower than it does, so minutes pass in seconds, for the kernel
  and the programs alike. What a test holds to seconds is held to them strictly at night.

## Behaviour settled here

What the protocol leaves open, or where the first choice was another. Each is a recommendation,
open to a ruling, unless it says that it is decided.

- A pin that is not four digits does not count as a wrong guess. It can match
  nothing, and the limit per source still counts it.
- The coordinator compares its WireGuard peers with its store every second, and puts them
  right at once.
- An address with leading zeros (`10.20.0.021`) is refused everywhere.
- A TCP packet from or to the edge whose header is cut off after the fields that the
  rules test passes the desktop helper, as it does in the kernel; the apps drop it.
  Whoever receives such a packet drops it.
- Decided: one spelling for one address. `Island/Apps` refuses IPv4 written as IPv6, zones
  without a name or on IPv4, and an empty list written as `,`, and keeps the setting it had;
  no working island has these (`TunnelTest.anotherSpellingOfAnAddressIsRefused`).
- Home starts the link to the edge on the key it had last, not on the base key. After
  a restart of home alone the link works at once instead of after three minutes; when
  the edge restarted too, it takes those three minutes.
- Home refuses to start without `edgeKeyFile`, since the edge would refuse all it asks,
  and with a roster on disk that does not read, since it would accept an older one.
- Home puts back within a second what somebody else changed on a member's peer or on
  the key of the link to the edge.
- An SSH serial never comes back: the newest certificate stays in the ledger when it has
  expired.
- A device has at most four open streams of the directory; a fifth ends the first.
- Home counts a stream from the edge as lost after 75 s without a word.
- A member replaces its key with a neighbour every two minutes while their link is
  direct, as the protocol says.
- A member and a machine remove their neighbours' peers when they start and when they
  stop, since their addresses would lead nowhere until it has paired with each again.
- A directory that the edge relays counts only when home signed it after the last one
  that the device knows, so that the edge cannot bring back where a neighbour was.
- A neighbour whose link fell silent is looked for from the first rung of its ladder, so that
  an address that worked is not passed over.
- An offer to home that fails over the link goes through the edge with the time of the
  first try, up to 5 s before. So the clocks of the two may differ by 25 s there.
- A member rejoins when its link to the edge falls silent, as `docs/reactive.md` says.
- The commands ask their questions on standard error, a line for each, so that standard
  output has only the answer.
- A certificate is in the ledger before it is signed, not after. One that was never
  signed then takes a serial, which harms nobody; one that was signed and not entered
  could not be revoked.
- A ledger that does not read stops home, which would otherwise use serials again and
  revoke nobody.
- The units of `install` get no core dumps and no swap. `--recovery-key` is still
  taken there and has no effect.
- `island roster show` needs no lock key.
- Digests and fingerprints are taken in lower case only, as every command prints them.
- The operator's commands wait up to 5 s for the socket of a coordinator that is just
  starting, since systemd calls it started before it serves.
- The desktop helper's messages have the kind of an object as its first field.
- It puts the filter against the edge in place before it brings the interface up, and
  takes a new interface away again when configuring it fails.
- It looks up the names of endpoints when a configuration is applied. An interface that
  it makes again later gets the same addresses.
- A resolver that did not switch is asked again after a minute or a network change.
- An app that does not take its news has its connection closed after 256 messages.
- The log says that a peer is silent also when it never answered.
- `--pkcheck` is read and ignored: polkit is asked over D-Bus.
- An agent takes messages of up to 4 MiB from the edge.

## What is not done

- The apps are still built with the Go in `mobile/packages/island_tunnel/go`;
  `Island/Apps` is written and compared with it, and waits to be put in its place.
- The programs of the edge and of home, `follow`, `machine` and `tunneld` run on Linux
  alone. A Mac has the other commands of `island`.

**In the member and the machine:**

- Shipping logs. `island follow` never did; the apps do.
- `Hub.Directory`, for a home without a stream for its directory. Every home has one since 0.3.
- `island follow` with single pins (`--host` and the rest, no descriptor) cannot
  rejoin, and never could: nobody told it where the edge is in public. The keys that the edge
  may hold are tried one after the other instead, three minutes each.

## Questions about the protocol

- **A limited member learns when every other device was last at home.** Home leaves
  the others out of `seen` for it, but `heard` carries everybody's key and last
  handshake. The protocol says a limited
  member is shown no neighbours on `WatchMembers`, and does not speak of `heard`.
  Leaving them out there too is recommended; the apps would then show such a member no
  "heard 20 s ago" for devices it cannot reach anyway.

## Layout

```
backend/          Kelp: the coordinator, the hub's agent and the command line
  Island/         the modules, each with its tests beside it
  Linux/          the modules that need Linux to compile
mobile/           Flutter: the app, Android, macOS and Linux
nix/              one file per concern
website/          the site and its documentation: Preact, prerendered to static files
protocol/         the specification, the wire format and the test vectors
nixos/module.nix  the coordinator, the agent and the tunnel helper as NixOS modules
```

The wire format and the test vectors come from the protocol's flake, the
`protocol` input. `nix run .#generate` writes the backend's messages
(`backend/Island/V1/Island.kelp`, committed) and the app's from
`protocol/proto`, and the check `generated` fails when the committed ones are
old. `Island.VectorsTest` fails when a vector is unknown to the backend's tests. One flake, one `nix flake check`, every operation a
`nix run .#<task>`.

## Not now

- iOS.

## Privacy

No address, name or key of the deployment lives in this repository. The
deployment supplies them through the module and the network descriptor its
invitations point at.
