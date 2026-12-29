# Event-driven island

The owner's words (2026-12-08): "I wanted a reactive model when change and
events are immediately propagated and the system works like a chain reaction.
Go event driven, build end to end."

Today most of island runs on clocks: the app asks home for its directory every
30 s, re-reads the roster and re-pairs every 2 minutes, checks the tunnel every
5 s, ships logs every minute; the edge heals a silent link by flipping its key
on a 64-second time bit; the agent asks the internet for home's address every
minute; a machine re-routes every second. A Mac that wakes after a night is
whole again only when those clocks line up: a minute at best, the watchdog's
5 to 15 minutes at worst. This document replaces them with events, and says
plainly which clocks stay and why.

## The rule

Every change is pushed by whoever sees it first, and every party acts on the
push at once. A clock is allowed only where no event can exist, and then it is
the one place that turns time into an event; nothing else in the system waits
on time.

## The clocks that stay

1. **Reading WireGuard.** The kernel and wireguard-go announce nothing about
   handshakes. Each machine and each tunnel keeps one sampler that reads the
   interface and publishes only transitions: a peer's endpoint changed, a link
   became alive, a link went silent (no handshake for 180 s, WireGuard's
   reject-after time). An app's sampler also reads what came and went, and
   says when a direct neighbour leaves something unanswered for 15 s. Nothing
   else reads `wg`.
2. **Key freshness.** Rotating the edge key and re-pairing are security
   policy: a recorded session is undone only up to the last fresh key. They
   stay on their 2-minute schedule, as a policy, never as a way to notice
   anything. In the apps a key with home that no handshake followed pauses
   the schedule for home until one does: a key nothing can use rotates
   nothing. A machine's SSH certificates are short-lived for the same
   reason, so the machine renews each at half its life. The revocation list is
   no clock: home tells it (`Hub.WatchRevoked`).
3. **Stream liveness.** A long stream speaks every 20 s whether or not it has
   news (the grpc skill): a quiet stream is the only sign a peer is gone.
4. **Directory freshness.** A signed directory is believed for five minutes;
   the hub re-signs and pushes before that, so a member never ages one out.
5. **One backstop each, for lost events.** Each recovery chain below has one
   timer that fires only if the chain did not finish, says so in the log, and
   is far longer than the chain: the point is that it never fires.
6. **Deadlines and settling.** A deadline the owner sets (a copied secret
   leaves the clipboard after its time), a call's deadline (a call that gets
   no answer is given up, and the chain goes on at its next event) and a
   burst of events settling into one (the network's 0.3 s, the log's 2 s)
   are not ways to notice anything.
7. **Home's pairing ladder.** A failed pairing with home is tried again after
   5, 10, 20, 40 and then every 60 s until it succeeds: no event announces
   that a restarting coordinator is back, and a device without home's key
   is cut off until it pairs.

Everything else in today's code that sleeps, polls or retries on a timer goes.

## Events and their chains

### A device wakes, changes network, or its tunnel starts

Sources: macOS `NSWorkspace.didWakeNotification` and the path monitor the app
already has; Android `ConnectivityManager` network callbacks; Linux logind
`PrepareForSleep(false)` and netlink link changes; the tunnel's own start, also
one the system made (connected when the app first looks, or brought back
after an upgrade replaced the extension).

Chain, at once, in order:

1. **Rejoin the edge** (new, below): the device sets its edge link to its base
   key and asks the edge, over the edge's public enrolment endpoint (which
   needs no tunnel), to do the same. The edge link handshakes within a second.
2. **Pair with home** over that link, or directly if home answers first. The
   command-line member first starts its link to home afresh on its key: a
   handshake sent before the sleep keeps WireGuard's five-second retry, whose
   clock stands still while the device sleeps; a pairing already in flight
   is ended and made again.
3. **Reopen home's directory stream** with the device's new local candidates.
4. **Ship logs** written while it slept.

No silence threshold, no time bit, no retry ladder in the way. If the device
cannot reach the edge at all, it reacts again on the next network event.

On Android the same callbacks also choose which network WireGuard's own
sockets go out of, bound again whenever the choice changes: a validated
network with a direct route to a peer's endpoint first (home's Wi-Fi while
home's endpoint is on it), otherwise the best network, validated and then
unmetered. GoBackend only protects its sockets from the tunnel, so unbound they
follow the system's default network, which may be mobile data while the phone
is on home's Wi-Fi, and home's handshakes are then answered where home never
sees them.

### Edge: `Enrolment.Rejoin`

```
rpc Rejoin(RejoinRequest) returns (RejoinResponse);

message RejoinRequest {
  string public_key = 1;
  int64 issued_unix = 2;
  // HMAC-SHA256 under the member's edge base key over "island/v1 rejoin",
  // a zero byte, the public key, a zero byte and issued_unix.
  bytes proof = 3;
}
```

The edge accepts it from an enrolled member whose proof checks, issued within
60 s of the edge's clock and later than the last rejoin it took from that
member; it sets the member's peer key to the base at once and journals it. The
rotation that follows moves the link off the base as now. This replaces
`healMembers`' time-bit flipping; its backstop is the base key after 10
minutes of silence with no rejoin.

A member issues each rejoin one second past its last one when two fall in the
same second (a network change right after a start), so the edge's replay rule
never refuses the second of them.

### Home's directory: `Hub.WatchDirectory`

```
rpc WatchDirectory(HubDirectoryRequest) returns (stream HubDirectoryResponse);
```

The member opens it on start and on every network event (its candidates are in
the request). The hub answers with the signed directory at once, then again the
moment anything in it changes for that member: a partner's endpoint or
candidates, a link alive or silent, the roster's version, home's public
address, services, the log drain; and as the stream's liveness message. It
replaces the 30-second `Hub.Directory` poll, which stays only for the command
line and old apps. The directory the edge relays carries the log drain too,
so a device that cannot reach home still learns where its logs go.

### The roster changes

The directory carries the roster's version; a member reads the history the
moment the version it sees is newer than its own. The 2-minute roster read
goes.

### A link goes silent or comes back

The tunnel's sampler publishes the transition. Silent toward home: pair again
now. Silent toward the edge: rejoin now. Alive again: the app's screen and
the directory change at once. The watchdog's 5/10/15-minute thresholds go; its
backstop restarts the tunnel only if a chain failed for 10 minutes.

### The tunnel's state

The platform pushes it: macOS `NEVPNStatusDidChange`, Android the VpnService's
own callbacks, Linux the helper on its socket. The app's 5-second tick goes;
the screen shows what was pushed.

### Home's public address

The edge already sees home's endpoint change the moment home's packets come
from a new address, and pushes it on `WatchPeers`; netlink tells the agent of a
local address or route change. Either makes the agent ask its two address
services at once and sign the answer. The once-a-minute ask goes.

### A machine's routes

A machine (`island machine`) re-routes when its directory stream or the
sampler says something changed, not every second.

### Logs

A line written to the log is an event: Dart's `note`, the macOS extension's
file (a dispatch source on the file), Android's plugin, the Linux helper. The
shipper sends a moment after the last of a burst (debounce 2 s), and again on
every network event; a failed send is sent again on the next event, with one
backstop retry after a minute. The per-minute timer goes.

### Retries

A failed call is retried when something that could make it succeed happens: a
network event, a link coming alive, a directory naming the peer. The
5/10/20/40/60 s ladders go, each with one backstop retry; home's pairing keeps
its ladder (clock 7).

## Tests

- Pure core: the sampler's transition function; the rejoin proof and its
  replay rules; the directory's change detection (what counts as news for a
  given member).
- VM: **a member that sleeps wakes whole**: the member VM is paused for 11
  minutes (past the edge's 10-minute backstop) while the edge rotates, then
  resumed with a wake event; its links to the edge and home handshake, and a
  ping to home answers, within 5 s. Today it takes minutes.
- VM: a roster change reaches every member within 1 s of the hub taking it.
- VM: the existing tests keep passing with every interval that is not a
  policy above removed.

## Done

Every timer in the app, the agent, the coordinator, the machine and the tunnels is either gone or listed above with
its reason; the wake test passes in CI; the apps are released and installed;
every host runs the new servers.
