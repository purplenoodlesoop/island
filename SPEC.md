# island

A private network of our own: WireGuard between a handful of machines and the
owner's devices, with a small coordinator of our own instead of anyone's
service. Traffic always goes directly to the hub at home; the coordinator only
tells members where the hub currently is.

## Why

The home line's address is dynamic: the provider gives a new one after every
reconnect. Members away from home must still find the hub, and none of the
usual ways is acceptable:

- a public DNS name for the hub publishes the home address;
- relaying through the public machine sends traffic through someone else's
  data centre;
- a hosted coordinator (such as Tailscale) puts a company and an account in
  the chain.

The public machine (here called *the edge*) has a fixed address and already
holds a WireGuard link to the hub that the hub dials, so the edge always knows
the hub's current address without anyone publishing it. island turns that
knowledge into a push to the members.

## Shape

```
member (phone, Mac) ──── data: WireGuard, directly ────▶ hub (home)
        │                                                  │
        └── control: WireGuard to the edge, gRPC only ──▶ edge ◀── hub dials it
```

- **The hub** is a plain WireGuard hub: every member's peer, forwarding
  between members, the island's resolver. The home router forwards one UDP
  port to it and nothing else.
- **The edge** runs the coordinator. Its own WireGuard link to the hub is
  dialled by the hub, so the edge learns the hub's address from the hub's
  handshakes.
- **A member** (a phone or Mac running the island app) keeps one WireGuard
  interface with two peers:
  - the hub, `AllowedIPs` the island's subnet: all traffic;
  - the edge, `AllowedIPs` the edge's island address (`/32`): only the
    coordinator's gRPC. Longest-prefix routing keeps everything else on the
    hub peer.

No traffic but the coordinator's messages ever reaches the edge.

## Between members

- **Names.** Every member has a name, from its enrolment and unique on the
  island. The hub's resolver answers `<name>.island` with the member's island
  address, taken from the signed roster.
- **Direct traffic between devices:**
  - The hub sees where every approved member is from authenticated WireGuard
    handshakes and signs that list as a **directory** (Ed25519 and ML-DSA-65,
    over `island/v1 directory`, a zero byte and the serialised `Directory`).
    The edge only relays it. The apps hold the hub's directory key from the
    network descriptor (below) and take a neighbour's endpoint from a
    directory less than five minutes old, never from the edge.
  - Two members first agree their pair's pre-shared key end to end (below).
    Until they hold one, neither has a peer for the other at all.
  - A member reaches another through the hub until a direct handshake is
    fresh; its `/32` moves to the neighbour's peer only then, and back after
    the handshake goes stale. The hub is the only fallback. Nothing between
    members ever passes the edge.
- **Local candidates.** Behind one router the hub sees every device at the
  router's address, which leads nowhere from inside, so the hub's view alone
  never links two devices on the same network. Every member, and every
  machine taking part (below), reports its own local candidates to the hub
  on `Hub.Directory` or `Hub.WatchDirectory`, over its link to the hub and so bound to the address
  the tunnel authenticated: its private (RFC 1918) and link-local IPv4
  addresses and its unique local or global IPv6 addresses, each with its
  WireGuard listen port. IPv6 link-local addresses are left out, since they
  mean nothing without the reporter's interface. The hub keeps at most
  eight per reporter for five minutes, drops anything else and anything
  inside the island's subnet, and answers with its directory carrying every
  member's and every taking part machine's candidates beside the public
  endpoints, signed as above. That copy goes only to members and the
  machines the hub declares, never to or through the edge; the directory
  the edge relays carries no candidates.
  - What members learn about each other: the addresses each device has on
    its local networks and its listen port, so a member knows which private
    networks the others sit on. Members are the owner's devices; nothing
    else sees them.
  - A member tries a neighbour's endpoints as a ladder: its candidates
    sharing a /24 (IPv4) or /64 (IPv6) with one of the member's own
    addresses, then the public endpoint, then the other candidates, ten
    seconds each, skipping any address the member holds itself (such as a
    container bridge every Linux machine has). The ten seconds bound one
    rung's handshake attempt; they never schedule another. After the last
    rung it rests on the public endpoint. In the apps the ladder starts again
    on an event (a network change, new candidates, the neighbour starting
    again), and only if none comes is it walked once more after two minutes,
    its one backstop, then rests until an event; a machine rests two minutes
    and starts again. A fresh handshake ends
    the search and the endpoint stays as WireGuard roamed it; a re-applied
    configuration never moves an endpoint that did not change. The /32 moves
    to the neighbour only on a fresh handshake and back after 180 seconds
    without one, as before, so a candidate that does not answer costs ten
    seconds and the hub carries the traffic meanwhile.
  - The apps also follow the device's own network: Android's connectivity
    callbacks, the Mac's path monitor and Linux's netlink address and route
    messages report the device's addresses whenever they change. A
    neighbour reached on an address that shared a /24 or /64 with one the
    device no longer holds moves to the hub at once instead of after 180
    seconds of silence; its ladder starts again from the new addresses, and
    its /32 comes back only on a handshake after the move. When the device
    comes onto a network where a neighbour has a candidate, that neighbour's
    ladder starts again at once from that candidate. A neighbour reached over
    the internet keeps the silence rule. Each change reads in the log in
    plain words, such as `network changed: laptop goes through home`.
  - On Android the addresses reported are those of the network the
    system's traffic uses, the best network outside the VPN, so a Wi-Fi
    network that stays connected after the system moved to mobile data no
    longer counts as the device's network. The watcher logs every network
    callback it receives, with the network's handle and transport, and every
    list it reports. Its one backstop, armed when it starts watching and
    re-armed by every callback, checks the system's list of networks once,
    a minute after the last callback, so a network that went without a
    callback still counts as gone; it never arms itself again, and logs
    each network it finds gone.
  - A candidate of an address family the device holds no address in, such
    as an IPv6 address on a network with IPv4 only, is no rung, and a row
    gives no "not answering" reason for it.
  - Each address the device reports carries the network it sits on:
    Android's network handle, the Mac's interface with a count that moves
    when the path loses that interface or its gateways change, and Linux's
    interface with a count that moves when an address goes, the link loses
    its carrier or the default route changes. The same subnet on another
    network counts as leaving one network and joining another. No SSID or
    BSSID is read, since both need the location permission.
  - An endpoint the hub only observed is never a local rung: a private
    (RFC 1918, link-local or unique local) endpoint the hub saw that is not
    one of the candidates the member reported itself, such as a router's own
    address when a device on home's network reaches home through hairpin
    NAT, is dropped; the ladder keeps the reported candidates and a public
    endpoint.
  - When the candidates the hub lists for a neighbour change, or the hub
    sees that neighbour at another public address than before, every other
    member and machine drops that neighbour's /32 at once and starts its
    ladder again; the /32 comes back only on a handshake after the change.
    A private address the hub sees, such as a router's own address when a
    device reaches home through hairpin NAT, or the device's own LAN
    address, is no move, however often it changes. The neighbour that moved
    reads the same listing of itself and drops every /32 of its own in the
    same way, so neither end stays direct while the other goes through the
    hub. A pairing that fails while a neighbour is direct drops that /32
    too, so the next attempt travels through the hub. The apps hold home's
    directory stream (`Hub.WatchDirectory`), which pushes each change at
    once; machines read the hub's directory as their section says.
    A member reports its candidates again as soon as its network changes,
    and once more if that report was already in flight.
  - A member or machine that starts without the peers it had (an app opened
    afresh, whose tunnel comes up with no neighbours until it meets them
    again, or `island follow` or `island machine` started again) picks a
    random start and reports it with its candidates on `Hub.Directory`. The
    hub signs each reporter's last start beside its candidates, only in the
    copy it serves itself. A member or machine that reads a new start for a
    neighbour it listed before drops that neighbour's /32 at once and starts
    its ladder again, as for a move, instead of answering it directly on a
    session the restarted end no longer holds until 180 seconds of silence
    run out; traffic goes through the hub meanwhile, and whichever of the
    two offers their pair key pairs again at once. Only the neighbour's own link to the hub sets its start and only
    the hub's signature carries it, so neither a stranger nor the edge can
    take a direct link down this way.
  - Switching a neighbour to another rung removes and re-adds that peer in
    the same in-place change, so WireGuard starts a handshake at once
    instead of carrying the old session to the new address until its next
    rekey.
  - Home publishes its own local candidates the same way, only in the copy
    it serves itself, to limited members too. An app on a network that
    shares a /24 or /64 with one of them tries that address for home as a
    rung: with no handshake ten seconds after the switch, or none for 150
    seconds after, it goes back to home's public endpoint. A tunnel that
    gives no reading of its handshakes counts as no handshake, so a tunnel
    that is down or being started again never keeps home on a local address
    it has not proven. The address that stayed silent is kept with the
    network under it and is not tried again while that network stays: the
    tunnel's own address coming and going, another address on another
    interface, or a new IPv6 address on the same network changes nothing,
    and a restart of the tunnel applies the public endpoint. It is tried
    again once the network under it changes, or when home's public endpoint
    has been silent too for 180 seconds. Leaving that network moves home
    back to its public endpoint at once. `island follow` and `island
    machine` reach home only on its public endpoint.
  - **Home's last known local candidates.** A member that comes onto home's
    LAN while home's public endpoint does not answer it (a port forward
    bound to the wrong card, a router without hairpin NAT) gets no fresh
    directory, so the rule above has nothing to try. The apps therefore
    keep home's local candidates from the last directory home signed for
    them, with the time it was signed, in the device's secure storage beside
    home's public endpoint, across restarts of the app and the tunnel. A
    newer directory from home replaces them, one listing none clears them,
    and leaving the island deletes them. A candidate from a directory less
    than five minutes old is a rung as above. An older one, up to 30 days
    old, is tried only once home has given no handshake for 180 seconds
    (counted from the tunnel coming up when it has had none since), only on
    a network that shares a /24 or /64 with it, and then exactly as the rung
    above: ten seconds, 150 seconds of silence, kept silent with the network
    under it, tried again on the same events. One older than 30 days is
    never tried. A handshake on it brings home's directory over the link,
    and that fresh directory takes over. The log says so, such as `home
    silent for 180 s: trying home's last known address 192.168.1.2:51820
    (listed 3 days ago)`. This reveals nothing new: the addresses are those
    home signed for this device, they stay on it and go nowhere, and the
    device sends only WireGuard initiations to them.
  - **Home dials a member on its own LAN.** A member that cannot reach
    home's public endpoint (a port forward bound to the wrong card, a router
    without hairpin NAT) has no directory from home, so it cannot learn
    home's local candidates. No channel carries them to it: home reaches out
    instead. Home keeps the local candidates each member last reported to
    it, for this alone and in memory, beyond the five minutes the directory
    keeps them, and never puts the older ones in any directory. When a
    member has had no handshake with home for 180 seconds and has reported
    a candidate that shares a /24 or /64 with an address home holds, home
    points its peer for that member at that candidate and sends it one
    keepalive, so WireGuard starts a handshake from home's side; each
    candidate gets ten seconds, in the order the member reported them, and
    a handshake ends it.
    The member's WireGuard takes home's LAN address from that handshake as
    it roams any peer, and from then on the link works as any other: the
    member reads home's directory over it, with home's candidates. Home
    tries when a member's handshake goes stale, when home's own network
    changes, and two minutes after its last try while the member stays
    silent, and stops trying a member a day after its last handshake, until
    it reports again. A public handshake from the member at any time moves
    the endpoint back as WireGuard roams it. This reveals nothing new: home
    sends only WireGuard initiations, only to addresses the member reported
    itself and only on networks home sits on, nothing reaches the edge, and
    only the member's key can answer. Each try reads in home's log, such as
    `dialling phone on 192.168.1.160:51841: no handshake for 180 s`,
    and its outcome, `phone answered on
    192.168.1.160:51841` or `phone did not answer on its LAN`.
  - The apps listen on a fixed port, 51820 plus the last octet of their
    island address, so their candidates name a port that stays the same.
- **Last heard.** The copy the hub serves itself also carries, for every
  approved member and every machine it declares, the time of its last
  handshake with the hub, zero when there was none. Like the candidates it
  never reaches the edge, which would otherwise learn when each device was
  last at home.
- **The hub's own endpoint.** Home routers often offer neither UPnP nor
  NAT-PMP, so the hub asks two independent HTTPS services for the home line's
  address and signs it into the directory only when they agree. The apps take
  the hub's endpoint from that signed directory alone; neither enrolment nor
  the edge tells them where the hub is. The edge can withhold the directory,
  which costs availability, but cannot point a device anywhere else.
- No member routes its internet traffic through the island. Only island
  addresses travel inside it.

## The contract

`proto/island/v1/island.proto` has four services:

- **`Island`**, on the edge's island address: over TLS pinned to the edge's
  certificate for the apps, in plaintext on the next port for the hub's agent
  alone, and on a root-only unix socket for the edge's own command line.
- **`Enrolment`**, the calls a device makes before it is a member, and its
  `Rejoin` (below), on the edge's public address.
- **`Hub`**, served by the hub's agent on the hub's island address: members
  deliver signed rosters straight to the hub, so the edge cannot hold back a
  removal.
- **`Machine`**, served on a machine taking part in direct links (below), on
  its island address: members agree a pair key with it there.

`Hub` also certifies SSH keys (`Certify`) and serves the revocation list
(`Revoked`), below.

Every call to `Island` carries `island-call: <unix time>.<tag>`, an
HMAC-SHA256 over `island/v1 call`, the method's path and the time, under a key
derived from the caller's link base (`island/v1 calls`). The edge takes the
caller's island address only as a claim and the tag as its proof, and refuses
a tag more than two minutes off. A process on the hub that is not root cannot
reach the coordinator at all.

## Enrolment

1. On a member's app, **Add device** calls `Invite` for a code and, when
   asked, four digits. The app itself writes the **invitation**:
   `island:enrol?code=<code>&edge=<host>:<port>&network=<digest>`, the edge's
   enrolment address and the digest of the network descriptor the inviting
   device holds, never one the edge names. It shows it as a QR code (about
   145 characters) and copies it as text for a device without a camera; the
   clipboard clears after ten minutes.
2. On the new device, the app generates its WireGuard key pair. **The private
   key never leaves the device.**
3. A device that does not hold the island's **network descriptor** fetches it
   (below) and takes it only when its digest is the invitation's. Four digits
   carry no digest, so they work only on a device that already knows the
   island: a build pinned to it, or one that joined it before.
4. The app encapsulates to the edge's static ML-KEM-768 key, pinned in the
   network descriptor, and seals the invitation, name, public key and a fresh
   ML-KEM-768 encapsulation key with ChaCha20-Poly1305 under a key derived from
   the shared secret (HKDF-SHA256, `island/v1 enrol request`). The answer is
   sealed the same way (`island/v1 enrol reply`). Each seal starts with its own
   random 12-byte nonce and ends with the 16-byte tag. A recording of the TLS
   session, which is TLS 1.3 only, reveals nothing to a quantum computer later.
5. The coordinator allocates an address, encapsulates to the device's key and
   adds the peer to the edge. Its link key is derived from that secret
   (`island/v1 enrol edge`) and is also the member's base. The hub learns of
   the device only from a signed roster.

What makes enrolment safe to leave open:

- An invitation lives 10 minutes and is used once.
- Only invitations made with four digits accept them, and five wrong PINs
  close those. Wrong digits never touch a QR invitation.
- Each source address gets ten attempts in ten minutes.
- Every refusal reads the same, whatever was wrong.

The edge's public endpoint uses a self-signed certificate, pinned in the
network descriptor. There is no public DNS name and no certificate in public
logs.

### The network descriptor

Every pin and setting a device needs, in one message, `Network`: the edge's
enrolment address, the DER of its certificate, its ML-KEM-768 key, the hub's
and the edge's WireGuard keys and addresses, the hub's directory key, the
subnet, the pool, the ports, the machines with their names, the first lock
keys, the roster floor and its pinned digest. It is the genesis the roster
chain starts from; lock keys and members change only through signed rosters,
and so does the descriptor itself (below).

- **Canonical and versioned.** Version 1. Fields in number order, defaults
  left out, nothing unknown: a reader re-encodes what it decoded and refuses
  bytes that differ, so one network has one serialisation, in Haskell and in
  Dart alike (both test suites hold the same vector).
- **Its digest** is SHA-256 over `island/v1 network`, a zero byte and those
  bytes, 43 characters of unpadded base64url in an invitation. The
  descriptor itself is about 7.5 KB with two lock keys, which is why the
  invitation carries the digest rather than the pins.
- **Served by the coordinator.** The operator writes it in the app's
  `deployment.json` form from the edge's and the hub's public keys
  (`network` in the NixOS module, `--network` for `install`); one that does
  not decode, or names other keys than the edge holds, stops the
  coordinator at start. Before the first roster there is nobody to approve
  anything, so the coordinator serves that file as written, read when asked
  for. From the first roster on it serves the approved version: the one the
  latest roster names, or, while no roster names one, the file as it was
  when the coordinator first served it under a roster, which it keeps as the
  island's first. `island-coordinator invite` prints the invitation as text
  and as a QR code for the approved version.
- **Fetched** with `Enrolment.Network`, on the enrolment port, over TLS the
  device cannot yet pin. The request carries SHA-256 over
  `island/v1 network request`, a zero byte and the code, never the code, and
  the edge answers only while an invitation with that code is open, under the
  same per-address limit and the same refusal as enrolment. It also carries
  the digest the invitation names, so an invitation from a device that has
  not yet taken the latest version still finds the version it names among
  those the edge has approved.
- **Kept** in the app's secure storage. Enrolment and every later call read
  the stored descriptor. Leaving the island keeps it, so the device can
  rejoin with four digits.
- **Builds.** A build with `mobile/assets/deployment.json` is pinned to that
  island: it refuses another island's invitation, and when it holds no
  descriptor yet (a fresh install, or one from before the descriptor) it
  stores the one made from that file, so those carry on without
  re-enrolling. Once a device holds a descriptor, the file never replaces
  it: a rebuilt deployment that differs from the held one is offered for
  approval like any other change (below), and takes effect only when two
  trusted devices approve it. Re-seeding on every launch would let any
  build, including one with a stale file, roll the island's pins back past
  an approved change without anyone signing; the build is as trusted as the
  device, but not more than the two devices that approve. A build without
  the file, the public app, joins any island from an invitation and uses
  what it stored; installed over a pinned build with the same signing key,
  it finds the descriptor that build stored.
- **Not signed by the hub.** A hub signature would be checked with the hub's
  key, which the descriptor itself names, so it proves nothing the digest
  does not; the anchor is the inviting device's own copy, and after it the
  roster chain.
- `island join <invitation> --network <file>` (or `--invite <text>`)
  fetches it the same way, over TLS it cannot yet pin, or in plaintext from
  an edge that serves enrolment without TLS (the request carries only the
  code's digest, and the answer counts only if its digest is the
  invitation's), checks it and saves it. It then enrols over TLS pinned to
  the certificate in that descriptor, as the apps do, and `island follow
  --network <file>` takes every pin from it and calls the coordinator over
  TLS pinned the same way; only a descriptor with no certificate means
  plaintext. The older flags still work, in plaintext.

### New versions of the descriptor

A new fixed machine, a new edge certificate, ML-KEM key or address, or a new
hub directory key reaches every device, public builds included, through the
roster chain:

- **Chained.** A later version names the digest of the one it replaces in
  `previous`; the first has none, so its bytes and digest are what they
  always were.
- **Approved like a change to the lock keys.** A roster names the digest of
  the descriptor in force from it on (`network`; empty while the island
  keeps its first). A roster whose `network` differs from the previous
  roster's is a descriptor change: it needs two distinct trusted lock keys,
  or the recovery key, under that previous roster's rules, and it must carry
  the new version's bytes beside the signatures (`SignedRoster.network`,
  unsigned, bound by its digest). The new version must decode canonically,
  name a `previous`, and, when the previous roster named a version, name
  exactly that one; only the recovery key may break that link, as it may
  the roster chain. A roster can never go back to an empty `network`. The
  members of a changing roster are checked against the new version's
  machines and pool. A roster that changes nothing keeps the version in
  force, and any bytes carried beside it are dropped.
- **Who may do what.** The hub verifies these rosters like any other and
  keeps them, carried bytes included, in its history, but cannot sign one,
  so it cannot make a version alone. The edge only relays: it stores
  proposals and approved versions and serves them, and cannot sign either.
- **Offers.** Nothing is approved without someone proposing it. When the
  coordinator's configured file differs in content (anything but
  `previous`) from the approved version, it offers the file, linked to the
  approved version, and logs it at start with every change in plain words;
  devices keep the approved version, and so do invitations, until two
  trusted devices approve. A pinned build whose file differs from the
  descriptor it holds offers its file the same way (`Island.OfferNetwork`,
  members only), and shows it on its own Your devices screen. Offers are
  unsigned and never applied by themselves.
- **Approving in the app.** Your devices shows each offer as a pending
  change, worded from the device's own copy, for example
  `Adds machine nas · 10.20.0.5`, `Replaces the edge's certificate` or
  `Replaces home's directory key`, with who offered it and "Approve it only
  if you made this change". Trust signs a roster naming the offer, linked to
  the version the device holds; it waits on the edge as a proposal, which a
  second trusted device shows with the same words and confirms, or the
  recovery phrase does. Both devices check every rule above before they
  sign. A waiting proposal is countersigned, never replaced: while the
  members list carries a proposal one version past the roster the device
  holds, whose carried version has an offer's content, that offer is not
  shown, so the proposal's Confirm is the only way to sign that version on
  the screen; and Trust on an offer first asks the edge again and, when a
  proposal like that is waiting, confirms it instead of signing a second
  one (or, when this device already signed it, signs nothing and says it
  waits for a second device).
- **Approving from the command line.** `island network --trust <file>
  (--lock <dir>)... [--phrase] [--from <descriptor>] [--out <file>]
  show | propose --network <file> | approve --proposal <file>` reads the
  hub's whole history verified from the pinned lock keys, prints the
  change in the same words, asks for a typed `yes`, and signs with every
  lock key given. With enough signatures it delivers to the hub; with one it
  saves the proposal for a second lock key to `approve`. `--from` gives the
  version in force when no carried copy of it is in the history, as for an
  island that still keeps its first.
- **Following.** Every device, the command-line member and every machine
  taking part follow the roster chain as before, from the hub's history, or
  the edge's while the hub cannot be reached, with the edge's stream as a
  fallback, verifying each link. When the roster they
  hold names another version than theirs, they take its bytes, from the
  roster that introduced it, their own kept rosters or the hub's history,
  check its digest and switch every pin: the edge's address, certificate
  and key, the hub's key and directory key, the machines. What a device
  follows is always the version the roster it holds names; the digest the
  roster signs is what makes those bytes approved.

What the owner's machines need when the descriptor changes: edit the
deployment as before (on the edge, the `network` file) and restart the
coordinator; it offers the new version and serves the old one until two
trusted devices approve. Keys the old version names must keep working until
then: a new edge certificate, ML-KEM key or hub directory key takes effect on
devices only after the approval, so an operator who rotates one keeps the old
one serving meanwhile, or accepts that devices wait until they approve.

## Lockdown

A device is a member only when a **roster** signed by a **lock key** admits it.

- A lock key is an Ed25519 key and an ML-DSA-65 key together; a signature
  needs both. It lives on a trusted device and signs only after Touch ID, a
  fingerprint or the device's code, asked for every signature: on macOS the
  keychain item itself demands it, on Android the keystore key is bound to
  each use, on Linux the helper keeps each user's 64 bytes of seeds in
  `/var/lib/island-tunnel`, readable by root alone, and signs only once
  polkit's `dev.island.sign` (`auth_self`) says yes for the asking process,
  with the app's reason as the dialog's message. Signing from the recovery
  phrase needs no polkit: the words are the authority.
- The roster lists every member (name, WireGuard key, island address) and the
  lock keys, with a version. The first lock keys are pinned in the hub's
  configuration and in the network descriptor, with the lowest roster
  version a fresh install accepts.
- **Renaming.** A member's name is the one the roster gives it. A roster
  that changes one member's name, and the name of the lock key (not the
  recovery key) that carried the old one, and nothing else, is a change to
  the members like admitting or removing one: one trusted lock key signs it.
  The new name follows enrolment's rules (trimmed, at most 64 printable
  ASCII characters, with a letter or digit) and its label must differ from
  every other member's. On Your devices a device that can approve renames
  any device from its row's menu; `island roster rename --public-key <key>
  --name <name>` does the same from the command line. The hub's agent, the
  apps and the command-line member take the new name from the verified
  roster, so the resolver answers to the new `<label>.<domain>` and no
  longer to the old one.
- **Chained.** Each roster names the SHA-256 of the one it replaces and has
  exactly the next version; a roster built on any other is refused, except
  that one signed by the recovery key may break the digest chain (never the
  version step). The hub keeps every roster it accepted and serves them as
  `Hub.History`, so a device or a wiped machine verifies its way forward link
  by link; devices that hold a roster the hub lacks deliver it again until the
  hub has it, and the hub hands the edge whatever the edge is missing, newer
  and older alike. The edge keeps every roster it holds too and serves them
  to enrolled devices as `Island.History` (none to a device still waiting),
  so a device that cannot reach the hub yet, as a new one cannot until it
  has verified the roster that admits it, walks the same chain from its own
  pins. The edge can withhold that history, never forge it: every link is
  verified exactly as from the hub. The
  hub and the edge refuse versions below the floor set in their configuration, and
  a machine or app with no roster of its own accepts as its first only the
  one whose digest is pinned beside the floor. That chain of signatures from
  the pinned digest is the only anchor: the recovery key is whichever one the
  roster trusts, and trusting a new one replaces the old, so there is at most
  one. A pin that does not decode stops the coordinator, the agent and the
  tools rather than being skipped.
- **Two to change the keys.** A roster that adds, removes or re-marks a lock
  key, or names another network descriptor, needs two distinct trusted lock
  keys, or the **recovery key**, which never lives on a device (below). A change signed once waits on the edge as a
  proposal. Another trusted device shows it only once its first signature
  verifies and the roster passes every rule, names the requester from that
  signature, lists every lock-key and member change, and countersigns it.
- The coordinator stores and relays rosters but cannot make one. The hub's
  agent and every app verify every signature and the version, check every
  field against the same rules (pool, machines' keys and addresses, names),
  and take peers, addresses, names and members only from the roster. The
  Your devices screen lists approved members from the verified roster;
  devices waiting for approval come from the edge and show a 96-bit
  fingerprint to compare.
- A new device waits after enrolment: it reaches the edge and nothing else.
- Keys between members and the hub, and between members, are agreed end to
  end: one side sends a fresh ML-KEM-768 key through the coordinator, the
  other answers with the ciphertext. Both sides keep the result: the hub in a
  root-only file, the apps in their secure storage. A new member's hub peer
  starts on a random key nobody knows, so nothing passes until they pair.
- The apps take the hub's and the edge's keys, addresses, routes and resolver
  from the network descriptor.
- **The recovery key** comes from a **recovery phrase**: 24 words of BIP39's
  English list, 256 bits of entropy and an 8-bit SHA-256 checksum. HKDF-SHA256
  (salt `island/v1 recovery`, info `lock keys`) turns the entropy into 64
  bytes: the Ed25519 seed, then the ML-DSA-65 seed. The phrase and the seeds
  are never stored on a device; the owner keeps the words.
  - Setting it up: on a trusted device, Your devices, Recovery phrase, Set up.
    The app shows the words (a copy goes to the clipboard marked sensitive and
    is cleared after a minute), offers the derived public key as a recovery
    lock key, and signs a roster trusting it in place of any earlier one;
    another trusted device confirms.
  - Using it: wherever a change waits for a second trusted device, the app
    takes the 24 words instead, checks they make the roster's recovery key,
    and countersigns. `island roster --phrase` reads the words from standard
    input, never the command line, reads the hub's whole history over the
    island, verifies it from the pinned lock keys, prints the full change,
    asks for a typed `yes`, signs and delivers to the hub. `--lock` still
    signs with a lock key kept in files, and given twice signs with both, as
    a change to the lock keys needs. Nothing on the edge can sign.

## Keys against a quantum adversary

WireGuard's handshake is Curve25519: someone who records traffic today and has
a quantum computer later can undo it. What they cannot undo is the pre-shared
key mixed into every handshake, so the island keeps those keys post-quantum
and short-lived:

- **Enrolment** is sealed under ML-KEM-768 (above).
- **Links to the edge.** Every two minutes each member, and the hub's agent,
  calls `Rotate` with a fresh encapsulation key, decapsulates the answer and
  derives the next key from the secret and its base (salt = base,
  `island/v1 rotate edge`). `Confirm` puts it on the edge's side. The
  ephemeral key is dropped. A device that never hears the confirmation keeps
  the previous key as a fallback; when a link stays silent, the device falls
  back to the base. A link counts as silent only from a real reading: a peer
  the tunnel has just (re)created, or that a device's sampler meets for the
  first time without a handshake, gets 180 seconds to handshake before its
  key moves. The rotation itself is policy, not a way to notice anything. A
  confirmation that went unanswered is tried again when the link to the
  edge handshakes or moves, and once more at its deadline. The apps confirm
  once: unanswered, they use the new key with the previous as the fallback,
  and if the link then goes silent they rejoin (below).
- **Rejoin.** A device that starts its tunnel, wakes or changes network calls
  `Enrolment.Rejoin` on the edge's public enrolment address (it needs no
  tunnel) and, once the edge answers, puts its edge link on its base key. The
  request carries the device's public key, the unix time and an HMAC-SHA256
  under its edge base key over `island/v1 rejoin`, a zero byte, the public
  key, a zero byte and the time in decimal. The edge takes it only from an
  enrolled member whose proof checks, issued within 60 seconds of the edge's
  clock and later than the last rejoin it took from that member (kept with
  the member, so a restart does not reopen a replay); it puts the link on the
  base key at once and journals it, and the next rotation moves it off the
  base as usual. The edge's one backstop: a member's link silent for 10
  minutes with no rejoin goes back on its base key, journalled when it fires.
  The apps rejoin as the first step of their wake chain (below) and the
  moment their edge link goes silent; they never cycle keys on a timer.
  The edge never cycles keys on a timer; it checks for that silence, and
  that its WireGuard peers still match its store, once a minute, and says so
  in the log only when it had to act.
- **Pairs.** Members pair with the hub at once and every two minutes after,
  and again whenever the hub link goes quiet; members pair with each other
  the same way. The new key comes from ML-KEM between the two ends. Each
  offer, and each member's answer, carries a MAC under a proof key that only
  the two peers can derive: HKDF-SHA256 over the X25519 agreement of their
  WireGuard keys (salt `island/v1 pair proof`, info both public keys, sorted).
  It does not depend on which pre-shared key either side last saw work, so a
  stalled rotation cannot leave the two sides unable to prove an offer. In
  the apps a failed pairing with a neighbour or machine is tried again on
  the next event that could make it succeed: a network change, the edge
  naming the neighbour again, or its link coming alive, with one backstop
  try a minute later if none comes; when that try fails too, the next such
  event (or the two-minute pairing) tries again and only it arms a backstop
  again. A failed pairing with home is never left waiting for an event:
  the apps, like the command-line member, try it again after 5, 10, 20, 40
  and then every 60 seconds until one succeeds, each retry logged
  (`pairing with home failed (attempt <n>): <reason>; again in <s> s`),
  and also at once whenever either link comes alive or the network
  changes, which does not restart the ladder. A success, or switching
  island off, ends the ladder; the next failure starts it again at 5 s.
  The two-minute pairing goes on beside it. An attempt with home that has
  not finished within 60 seconds counts as failed, so no stuck call can
  hold back the attempts after it. A coordinator restart so costs a device
  seconds, never an off and on.
- **The command-line member** (`island follow`, used by the VM test) applies
  the apps' rules: neighbours only from a roster it verifies from a pinned
  trust file or the network file its join saved, every endpoint only from the hub's signed directory. Started from a network file, it rejoins the edge on start, before pairing with home, and again a second after each burst of link or address changes the kernel reports (rtnetlink).
- **Machines.** Links between the operator's machines keep the pre-shared keys
  written on each machine, which never crossed a network.

## Coordinator (`backend/`, Haskell)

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
  command-line member reads its link to the edge through a sampler of its
  own; its pairing with neighbours and its roll-back still read WireGuard
  themselves, on their own timers, until the member is converted too.
- Picks the hub's peer by its public key and notices a change of the hub's
  endpoint at the sampler's next transition. Reading local kernel state is
  cheap; nothing is asked over the network. `WatchPeers` carries where the
  edge sees the hub, so the hub's agent hears of a move at once.
- Puts its WireGuard peers back to what its store says when a device enrols
  or is removed; a once-a-minute backstop does it again, logged only when
  it had to change anything.
- Serves `Island` on the edge's island address only, never on a public
  address, to callers that hold their link's key (the call tag above). Waiting
  devices see only their own entry: no roster, no neighbours, no endpoints.
- Keeps enrolled devices with their public key, address and the keys of their
  links to the edge, and every signed roster it holds, in SQLite on the edge
  (beam). The edge's own WireGuard
  peers follow the store. It keeps no key between members or with the hub.
- **The hub agent** (`backend/`, the same Haskell package) runs on the hub. It
  holds a `WatchPeers` stream from the coordinator, verifies every roster
  itself and keeps the hub's WireGuard peers equal to the roster's members.
  Machines declared in the host's configuration are left alone. It also:
  - asks two HTTPS services at once for the home line's address when it
    starts, when netlink reports a local address or route change, and when
    the edge's `WatchPeers` shows the hub's endpoint moved, and signs it
    into the directory when they agree, so the edge never says where the
    hub is. Its one backstop asks again a minute after an ask that found no
    agreed answer, saying in the log that the address is still unknown, and
    otherwise once an hour, logging only an answer that had changed
    unnoticed;
  - publishes its directory to the edge when its members, roster, public
    address, log drain or a link's state changes, and re-signs it every two
    minutes so it never ages out;
  - waits for its WireGuard key at start on netlink link changes, with a
    logged 30-second backstop, as `island machine` does; reopens a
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
    costs a few minutes, never the link;
  - takes pair offers from members over their working link first
    (`Hub.Pair`), so the edge carries a re-pairing only when that link is
    down, and knows an offer by a digest of its encapsulation key, so a
    replay through the edge is ignored;
  - keeps pair keys, the last confirmed keys and every unconfirmed change
    on disk, readable by root only, and restores them and its members from
    its own roster when it starts, so neither a crash nor a reboot leaves a
    link waiting on the edge;
  - caps what it accepts from the edge at 1 MiB a message, after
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
  - reads the log drain's public key files every 2 s, since the drain
    announces nothing when it writes them, and acts only when they changed;
    endpoints and links come from the WireGuard sampler above;
  - signs its own name, when the host gives it one
    (`services.island.agent.name`), into every directory;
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

Pure core first, tested on its own:

- parsing a `wg show dump`;
- picking the hub's endpoint;
- the change detector;
- the member check;
- invitation rules: expiry, single use, the PIN attempt limit;
- address allocation;
- the difference between wanted and actual peers.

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
    `VpnService`, in Kotlin.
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
    logind sends `PrepareForSleep(false)` (followed with `busctl monitor`,
    matched to logind's own name) or netlink reports a link or address
    change on any interface but the tunnel's own, and each line the helper
    writes to that user's log (`log`). A network change also has the helper
    look at the tunnel at once and try a failed start again now. An app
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
    the stream (an older server) the app asks `Hub.Directory` instead, on
    the same events and once a minute.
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
    event; the later steps run anyway.
  - **Link transitions.** A link is alive while its last handshake is
    younger than 180 seconds. When home's link goes silent the app pairs
    with home at once; when the edge's does, it rejoins at once; when
    home's comes back, it reopens the directory stream.
  - **The tunnel's pushes.** The tunnel tells the app what it sees on the
    `island/events` channel (`TunnelEvent`): its state (`state`), a
    peer's latest handshake whenever it changes and when it passes 180
    seconds (`link`, the public key and the handshake in Unix
    milliseconds), a wake (`wake`) and each log line it writes (`log`); it
    answers `pushes` with true once it does. Until a platform's tunnel
    pushes, the app itself is that tunnel's one WireGuard sampler and reads
    it every five seconds: the system's state always, so a tunnel brought up
    while island is off is noticed and taken down, and while island is on
    its handshakes and running configuration too, passing on only what
    changed. It stops once the platform answers that it pushes, and runs
    again only when that platform's push connection ends; nothing else in
    the app reads the tunnel on a timer.
    On Linux the app reads these from the helper's `watch` connection on
    `/run/island/tunnel.sock`: `pushes` is true when a `watch` call answers
    `watching` (that connection is then closed), and false when it answers
    an error (an older helper) or the helper is missing. The events are the
    frames after the `watching` reply, each decoded as a `TunnelEvent`; the
    helper sends a link's handshake in Unix seconds and the app turns it
    into milliseconds (0 stays 0); an unknown frame is skipped. Cancelling
    closes the connection. When the connection ends or fails (the helper
    restarted), the app goes back to reading the tunnel every five seconds
    and asks `pushes` again with each read until it answers true, then
    watches again; the helper sends the state and every link at once on a
    new watch, so nothing is missed.
    On macOS the plugin pushes: the tunnel's state from
    `NEVPNStatusDidChange`, the Mac's wake from
    `NSWorkspace.didWakeNotification`, and what the extension sees through
    one `events` request the app keeps open at it, which the extension
    answers the moment it has a push and otherwise empty after 20 s (the
    stream's liveness), so the app asks again; one request is held at a time,
    a new one answering the old empty. A held request counts as the app speaking until
    it is answered, across a sleep too, so a Mac waking after a long sleep
    keeps its neighbours. When the running extension does not answer that
    request (one started before an update), the plugin itself reads its
    handshakes every five seconds, passing on only what changed, and asks for
    its pushes again with each read until it answers. The extension's one sampler reads its handshakes every five
    seconds and pushes only what changed; its log file is watched with a
    dispatch source and each new line is pushed. Nothing on macOS waits on a
    timer for the tunnel's state: a start or a stop waits for the system's
    state push, with a logged backstop of 10 s and 5 s.
    On Android the plugin pushes, and answers `pushes` with true: the
    tunnel's state from `GoBackend`'s state callback, which runs on every
    start and stop and when the system revokes or destroys the VPN service;
    each link from the plugin's one WireGuard sampler, which reads
    `GoBackend`'s handshakes every five seconds and publishes only the
    transitions of the core's sampler (a new handshake, alive, silent after
    180 seconds, forgotten), a new handshake and a silence each as a `link`;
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
  - Android: built with Nix (`nix run .#apk`), signed with a release key
    handed in through the environment, installed directly.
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

## Machines

The hub, the edge and any other fixed machine stay plain WireGuard, declared
in each machine's own configuration. A fixed machine on the hub's local
network reaches the hub there. The edge gains a peer for each enrolled member,
for the control link.

**A machine taking part in direct links.** A fixed machine whose only static
peer is the hub can opt in with `services.island.machine` (`island machine`),
so members on its network reach it without the hub:

- It reads the network descriptor from a file on the machine; its key must
  be among the descriptor's machines. It verifies the roster from the
  descriptor's pins, reading it from `Hub.History` whenever a directory
  shows a newer roster. It holds `Hub.WatchDirectory` with its own
  candidates, and opens it again with its new candidates on every netlink
  link or address change; a stream silent for three liveness intervals
  (60 s) is taken as ended, and one that ended is opened again at once when
  it served and lasted 30 s, and otherwise when its link to the hub
  handshakes or moves or the network changes, with a logged 30-second
  backstop.
- It re-routes when the directory stream brings a directory or its one
  WireGuard sampler publishes a transition, never on a fixed interval: the
  only waits are deadlines its own state holds (a candidate's trial running
  out, and a new pair key that no handshake followed within 180 s).
- Members learn that it takes part only from the hub's directory, which
  lists a declared machine while it reports. They then offer it a pair key
  directly, on `Machine.Pair` at its island address and the hub's port for
  `Hub` (740), through the hub until the direct link works; the edge never
  carries it. The offer and the answer are MAC'd under the pair's proof key,
  as between members, and the machine takes an offer only from the roster
  member whose island address the call came from.
- It adds a peer for each member that pairs, tries that member's ladder as
  members do, and moves the member's `/32` to it only on a fresh handshake.
  Its hub peer, and every peer the host configures (the module passes those
  of `networking.wireguard.interfaces.<interface>.peers`), are never touched,
  so the hub route always works. It removes the peers it added when it
  starts and stops, and drops a member the roster removes.
- The module opens the port on the island interface only; the WireGuard
  port can stay closed, because the machine dials its neighbours' candidates
  itself and their answers come back on that flow.

## Limited members

A member the owner wants to reach only some of the island, such as a
guest's laptop, is **limited**: it is declared by name with its island
address in the edge's configuration (`services.island.coordinator.limited`).
The coordinator then:

- lists each declared name whose address is still free, in the pool and not
  enrolled, to approved members that are not limited themselves, with the
  members on `Members`. The apps' "Add a device" offers those names beside
  an ordinary invitation; choosing one opens an invitation for that name,
  which replaces any invitation still open for it. A name already enrolled
  is not offered, and an invitation for it is refused. Joining and the
  owner's approval are the same as for any device;
- gives a limited address out only to an invitation for its name. The edge's
  command line can still open one by address, `island-coordinator invite
  --address <address>`, over the admin socket; only it may name an address
  directly, and no other open invitation may name it. The device that
  redeems it enrols at exactly that address, or is refused if it was taken
  meanwhile. An ordinary invitation's allocation skips every limited
  address, so the address is known before the device enrols and stays its
  own;
- relays a limited member's pair offers with the hub alone: an offer from it
  to another member, or from another member to it, is refused, so it never
  holds a pair key with anything but the hub and never has a direct link
  with another member;
- shows it no neighbours on `WatchMembers` (its roster, its offers and the
  hub's directory still reach it, since it needs the hub's endpoint);
- refuses its invitations, so it cannot bring in devices of its own.

What a limited member reaches through the hub, and on each machine, is the
hosts' firewalls to decide: the hub forwards its traffic only where the
operator allows, and a machine taking part in direct links filters what it
accepts from that address. The coordinator only keeps it from links that no
firewall in the operator's hands could see. The hub's agent, given the same
names and addresses, signs into a limited member's directory only the
services that name it, so its app lists none it cannot open.

## SSH by identity

A device or machine logs in over SSH by its island identity, never by a key
someone copied into a file. Every machine's sshd trusts one certificate
authority, the island's, and reads no `authorized_keys` at all
(`AuthorizedKeysFile none`); a key without a certificate from it opens
nothing.

### The authority

- **It lives on the hub.** The hub's agent makes an ed25519 key with
  `ssh-keygen` on its first start, in `/var/lib/island-agent/ssh/ca`,
  readable by root alone in a directory only root may enter. It never
  leaves the hub except as the encrypted backup the deployment makes of
  that directory, and nothing prints it. One key signs both kinds of
  certificate; the certificate's own type keeps them apart, since sshd
  takes only user certificates from `TrustedUserCAKeys` and ssh only host
  certificates from `@cert-authority`.
- **OpenSSH's own tool signs.** The agent runs `ssh-keygen -s` for every
  certificate and `ssh-keygen -k` for the revocation list, so the
  certificate and KRL formats are OpenSSH's and nothing of them is
  reimplemented; no Haskell library for them is maintained and audited
  as OpenSSH is. The core only reads a certificate's fields (its key,
  serial, type, principals, validity and signer) to check what the hub
  handed back and when to renew it.
- **Who asks.** `Hub.Certify` takes an OpenSSH ed25519 public key the
  caller made itself; the private key never leaves the caller. Like every
  `Hub` call it is served on the hub's island address, so the caller is
  known only by the island address its tunnel authenticated:
  - a member by the roster, its principal the DNS label of its roster
    name (`Alice Laptop` signs as `alice-laptop`);
  - a machine by the hub's configuration: the hub itself by
    `services.island.agent.name`, the edge and each declared machine by
    the `name` its entry gives (`services.island.agent.machines`,
    `services.island.agent.edge`). A machine without a name, or whose
    name is not a DNS label, is not certified.

  A member whose label is a machine's name is not certified at all, so no
  roster name can take a machine's principal.
- **Only root speaks for a machine.** A device is one person's, so any
  process on it may ask for its member's certificate. A machine is shared
  by its users and services, so the hub issues a machine's certificates,
  host and user alike, only to a call from a privileged source port, below
  1024, which only root (or a process holding `CAP_NET_BIND_SERVICE`) can
  bind. `island ssh run` dials the hub with peculiar-rpc's
  `PrivilegedPort` source, which binds a free port from 1023 down to 512
  before it connects and never falls back to an ephemeral one. Any other
  process on the machine reaches the hub from an ephemeral port and gets
  nothing. This holds while the machine keeps Linux's default
  `net.ipv4.ip_unprivileged_port_start` of 1024, as NixOS does.
- **What it signs.** A user certificate names one principal, the holder's
  name, with key id `<name>/<serial>`. A host certificate, for machines
  alone, names the machine's name, `<name>.<domain>` and its island
  address. Serials count up from one and are never reused. Certificates
  carry OpenSSH's default extensions and no critical options; what a
  login may do is the target machine's decision (below).
- **Lifetimes.** Both kinds are valid for seven days, from five minutes
  before issue to allow for clocks. Clients renew at half the lifetime, so
  three and a half days of the hub being away cost nothing, and renew at
  once when the key changed, the authority changed or the certificate is
  on the revocation list. No one is asked anything.
- **Revocation.** The hub keeps a ledger of every certificate it issued
  (serial, holder's WireGuard key, type, principals, expiry), dropping
  each once expired. `Hub.Revoked` answers with a KRL of every unexpired
  certificate whose holder is no longer what it was certified as: a
  member the roster removed or renamed, a machine taken out of the
  configuration or renamed. It is answered only to members and named
  machines, with the authority's public key and the hosts the island's
  host certificates name, machine by machine: its name, `<name>.<domain>`,
  then its island address. Removing a device from the roster therefore
  cuts its SSH everywhere at once: the hub no longer identifies it, so it
  gets no new certificate, and every machine's `island ssh` reads the new
  KRL within ten seconds and sshd refuses its certificates from the next
  login (`RevokedKeys`).

### Machines (`services.island.ssh`, `island ssh run`)

`island ssh run` runs as root on every machine that takes part, the hub
included, dials the hub from a privileged source port, and every ten
seconds:

- reads `Hub.Revoked` and keeps, in `/var/lib/island-ssh`, the KRL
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
change, with one backstop six hours after the last time, and keeps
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
the same six-hour backstop while island is on,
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

### Against SSH

Hostile here: the edge, the network, a device after its removal, and any
member logging in where it was not meant to. Whatever they do:

1. No key logs in without the island's certificate: sshd reads no
   `authorized_keys` and trusts only the island's authority.
2. Nobody but the hub signs: the authority's private key exists only on
   the hub, and the edge never carries a `Hub` call.
3. Nobody is certified as someone else: the hub names the principal from
   the address the tunnel authenticated and from the roster or its own
   configuration, never from the request; a member cannot take a
   machine's name.
4. A removed or renamed holder's certificates stop working everywhere
   within one KRL round, about ten seconds, and it gets no new one.
5. A principal reaches only the users, commands and sources the target
   machine's own configuration grants it.
6. A client cannot be pointed at an impostor host: host certificates
   come only from the hub, for the names and address of a machine the
   hub's configuration declares, and a revoked one is refused.
7. Only root on a machine gets that machine's certificates: the hub
   issues them only to a call from a source port below 1024, so an
   unprivileged user or service on the machine cannot become the machine
   anywhere it is trusted.

What they can do: a machine that cannot reach the hub keeps its last KRL,
so a removal reaches it only when it does, and certificates it holds lapse
after seven days; the edge sees nothing of this. Settled, so reviews do not
reopen them:

- **Days, not hours.** Seven-day certificates renewed at half let a device
  work through a long absence of the hub; revocation, not expiry, is what
  cuts a removed device.
- **No prompts, no recording, no extra limits.** Certificates are renewed
  without asking anyone, sessions are not recorded, and nothing limits a
  login beyond what the target's configuration grants.

### Break-glass

Island builds nothing for the case where the hub, the KRL or the
certificates fail: the machines' own consoles are the way in, the
provider's VNC console for a rented machine and the physical console for
the owner's own. They do not go through sshd, so no island state can lock
them.

## Against the edge

The edge is usually a rented machine, so the island assumes it may be hostile. These
hold whatever it does, and a change that weakens one is a defect:

1. It cannot admit a device, remove one, or change the lock keys: only a
   roster signed by trusted lock keys does, and the hub and every device
   verify it.
2. It cannot learn a pair key or a key agreed between members: keys come from
   ML-KEM between the two ends, and answers are signed or MAC'd by them.
   Nor can it forge or alter an offer it relays: offers and members' answers
   are MAC'd under a key derived from the two ends' WireGuard private keys,
   neither of which it holds.
3. It cannot point a device anywhere: keys, routes and DNS come from the
   network descriptor, and endpoints only from the hub's signed directory.
4. It cannot hand a joining device another island: the device takes the
   descriptor only when its digest is the one in the invitation, which the
   inviting device computed from its own copy and which travels out of band.
   Before the device holds the pins, the edge sees only a digest of the
   code, so an observer of that unpinned connection cannot enrol with it.
5. It cannot carry members' traffic: a device's peer for the edge carries
   only the edge's own address, and the tunnel drops everything to it but the
   gRPC port.
6. It cannot keep a link down for more than a few minutes: re-pairing goes
   straight to the hub while their link works, and the hub keeps what it
   needs to recover on its own disk. The one exception is the hub's public
   address changing: devices learn the new one only from the signed
   directory, which the edge relays, so while it withholds that they wait.
   With no public record of the home address and no hole punching, nothing
   else can tell them.
7. A member cannot act for another: the hub binds every call to the address
   the tunnel authenticated, and every offer to that member's key.
8. It cannot learn or forge anyone's local network: members report local
   candidates straight to the hub over their own link, the hub signs them
   only into the directory it serves members and declared machines itself,
   and devices take a candidate only from a directory the hub signed. A
   candidate the edge invents is never tried.
9. It cannot change the descriptor: a new version takes effect only through a
   roster that two trusted lock keys or the recovery key signed and that
   names its digest. The edge can offer one and relay a proposal, and the
   devices that approve show what changes; it cannot alter a version it
   relays, push a proposal signed once through, or replay an approval onto
   other bytes, since the hub and every device check the signatures, the
   digest and the link to the version in force. A compromised hub cannot
   either: it holds no lock key.

What it can do is stop enrolment, withhold the descriptor and stop serving
the stream, which costs convenience, not the links already made.

Settled trade-offs, so reviews do not reopen them:

- **Links over forgetting.** The hub keeps pair keys on disk rather than in
  `/run`. Keys gone with a reboot would protect recordings against someone
  who later images the disk, but would hand the edge a veto over every link
  after each reboot. The machine keys already live on that disk.
- **Invitations from the edge's own command line** take their digest from the
  edge's file, so they are as trustworthy as the edge; the operator who runs
  it there trusts the edge already. Invitations from an app carry the digest
  of that app's copy.
- **A text invitation travels however it is sent.** Whoever reads it within
  its ten minutes can use the code once, as with a photographed QR code; the
  device it enrols waits for approval, and the approving device shows its
  fingerprint to compare.
- **The edge sees timing.** It relays offers when the direct path is down and
  receives the hub's logs, so it learns when pairs change, never to what.

## Tests

- **Haskell:** the pure core, as above.
- **Dart:** building a tunnel configuration from an `EnrolResponse` and from a
  `WatchHubResponse`, the enrolment screens' input rules (PIN, invitation as
  QR payload and as text), the descriptor's encoding and digest against the
  vector the Haskell tests hold, and the stored descriptor: a pinned build
  seeds it and leaves the membership alone, a later public build finds it.
  And idling: hearing the held roster again checks no signature, a waiting
  proposal re-listed unchanged is not checked again, and a long log is cut
  into the same batches off the UI isolate.
- **Haskell, the descriptor:** hedgehog properties that it round-trips
  canonically, that any single change to a field moves its digest, that
  foreign bytes and other versions are refused, and that invitations
  round-trip as text.
- **Haskell, new versions:** hedgehog properties, pure and with real
  signatures, that versions chain from the one in force, that a change
  needs two distinct trusted lock keys or the recovery key, that unsigned
  versions and versions the hub's own key signs are refused, and that the
  edge's forgeries are: missing or swapped carried bytes, altered roster
  bytes under the old signatures, a version linked to a stale one, and a
  return to the first. Dart holds the same checks for the app's rules, a
  rebuilt pinned deployment that is offered and never taken, and the plain
  words.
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
  A response past the client's receive limit is refused in peculiar-rpc's
  own tests.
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
- **Dart, the chain:** a fresh device whose pins predate a change to the
  lock keys refuses the roster that admits it when heard alone, and is
  approved once it hears the chain from its pins.
- **Haskell, SSH:** hedgehog properties that public keys and certificates
  read back exactly and nothing but a whole ed25519 key is taken, that a
  member never takes a machine's name and only machines get host
  certificates, that removing or renaming a holder revokes exactly its
  unexpired certificates, that renewal falls due at half the lifetime,
  and that a principals line reads back as sshd reads it while unsafe ones
  are refused. Dart: the Include goes first and once, and the Mac's
  configuration applies to island hosts alone.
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

## Layout

```
proto/            the contract
backend/          Haskell: the coordinator and the hub agent
mobile/           Flutter: the app, Android, macOS and Linux
nix/              one file per concern
nixos/module.nix  the coordinator, the agent and the tunnel helper as NixOS modules
```

One flake, one `nix flake check`, every operation a `nix run .#<task>`.

## Not now

- iOS.
- Reaching the hub's neighbours from outside without the hub. A fixed machine
  behind the hub's router has no address of its own on the internet, so
  devices away from home reach it through the hub (devices at home link to
  it directly when it takes part), and while the hub is down only the local
  network reaches it. A port forwarded to it would give it direct links from
  anywhere; that is left for later.

## Privacy

No address, name or key of the deployment lives in this repository. The
deployment supplies them through the module and the network descriptor its
invitations point at.
