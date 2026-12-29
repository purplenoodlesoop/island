# island

A private network of our own: WireGuard between a handful of machines and the
owner's devices, with a small coordinator of our own instead of anyone's
service. Traffic goes directly to the hub at home; the coordinator only
tells members where the hub currently is, and carries sealed packets between
two members only while the hub is gone.

This is the island protocol: what each party does, what it may trust and what
crosses the wire. `proto/island/v1/island.proto` is the wire format, and
`vectors/` holds test vectors every implementation reproduces byte for byte.
Where this document says *the
apps* or *the command-line member*, it means any member's implementation.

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

No traffic but the coordinator's messages reaches the edge while the hub
answers. What it carries when the hub is gone is under "Standby", below.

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
    the handshake goes stale. The hub is the only fallback while it answers;
    while it does not, there is the standby (below).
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
  - A direct link can die without either network changing. When an app has sent
    a neighbour something that asks for an answer (data, or a handshake; only a
    keepalive asks for none) and nothing has come from it for 15 seconds, it
    moves that /32 to the hub at once. Keepalives count as nothing while the
    app sends again and again, since a neighbour that hears nothing sends them
    all the same. The neighbour may have nothing to send and so see nothing,
    and it takes what comes through the hub only once it has given the direct
    link up as well. So the app also reports a new start (below), at most every
    two minutes for one neighbour, on which every other member and machine
    gives up its link to this app; the app gives up its own to all of them.
    The log says `laptop does not answer directly: through home until it does`.
  - Whenever an app gives up a direct link, for whatever reason, it removes and
    re-adds that peer in the same in-place change, so a handshake is tried at
    once and again every five seconds. Else the next one would be the rekey, up
    to two minutes later, and until then the other end, which may count the
    link as direct already, would drop what comes through the hub. Nothing of
    this changes the wire, and older versions understand it.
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
(`Revoked`, and `WatchRevoked` as a stream), below.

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
  bytes that differ, so one network has one serialisation in every
  implementation (`vectors/vectors.json` holds one with its digest).
- **Its digest** is SHA-256 over `island/v1 network`, a zero byte and those
  bytes, 43 characters of unpadded base64url in an invitation. The
  descriptor itself is about 7.5 KB with two lock keys, which is why the
  invitation carries the digest rather than the pins.
- **Served by the coordinator.** The operator writes it from the edge's and
  the hub's public keys; one that does not decode, or names other keys than the edge holds, stops the
  coordinator at start. Before the first roster there is nobody to approve
  anything, so the coordinator serves that file as written, read when asked
  for. From the first roster on it serves the approved version: the one the
  latest roster names, or, while no roster names one, the file as it was
  when the coordinator first served it under a roster, which it keeps as the
  island's first. Invitations name the approved version.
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
- **Not signed by the hub.** A hub signature would be checked with the hub's
  key, which the descriptor itself names, so it proves nothing the digest
  does not; the anchor is the inviting device's own copy, and after it the
  roster chain.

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
  members only), and shows it to its owner. Offers are
  unsigned and never applied by themselves.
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


## Lockdown

A device is a member only when a **roster** signed by a **lock key** admits it.

- A lock key is an Ed25519 key and an ML-DSA-65 key together; a signature
  needs both. It lives on a trusted device and signs only after its owner
  confirms in person (a fingerprint, a face or the device's code), asked for
  every signature, enforced by the device's own key storage rather than by
  the app. Signing from the recovery phrase needs no such confirmation: the
  words are the authority.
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
  every other member's. The hub's agent, the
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
  and take peers, addresses, names and members only from the roster. A
  device lists approved members from the verified roster; devices waiting for approval come from the edge and show a 96-bit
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

## Standby

While the hub is silent, the edge may carry the packets of the WireGuard link
that two members have with each other. It carries them as they are, sealed
under keys that the two agreed end to end, and is no peer of either on that
way. It is optional for an edge, and off without public UDP ports for it.

- **Silent** means no handshake with the hub for 180 seconds. The edge and
  each member judge that by their own link to the hub, and a member's word or
  the edge's counts for nobody else. A member that has just started waits the
  180 seconds.
- **Passages.** While the hub is silent for the edge, it keeps one passage for
  each pair of approved members that are not limited and have a handshake with
  the edge in the last 180 seconds: two UDP ports on its public address, one
  for each of the pair. It forwards what arrives at one port from the other
  port to where the other member last sent from. A datagram counts only when it
  comes from the address where WireGuard last authenticated that port's member;
  any other is dropped without an answer. The edge answers nothing itself. When
  a member's address changes, the pair gets other ports.
- **Doors.** `WatchMembersResponse.doors` names a member, for each other member
  with a passage, the port of its own end. A member takes the *port* alone from
  it, and the address from its own link to the edge.
- **Use.** A member uses a door only while the hub is silent for it, and only
  for a neighbour that it holds a pair key with and has no direct link with. The
  door comes after the neighbour's candidates on the member's own networks and
  the search rests there. As on any link, the neighbour's `/32` moves to its
  peer only on a fresh handshake. Pairs go on replacing their keys, through the
  edge as before.
- **Return.** At its first handshake with the hub a member gives up every link
  that leads through the edge, and traffic goes through the hub. Once the edge
  hears the hub it opens no more passages, and it closes all of them after 180
  seconds.
- **What stays with the hub.** The edge signs no roster and no directory,
  admits nobody, routes nothing for an island address and answers no name.
  A member takes names from the roster it verified. Limited members and machines
  have no passage.

An edge without the standby sends no doors, and a member that does not know
them skips the field, so each works with the other as before.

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
- **Machines.** Links between the operator's machines keep the pre-shared keys
  written on each machine, which never crossed a network.

## Machines

The hub, the edge and any other fixed machine stay plain WireGuard, declared
in each machine's own configuration. A fixed machine on the hub's local
network reaches the hub there. The edge gains a peer for each enrolled member,
for the control link.

**A machine taking part in direct links.** A fixed machine whose only static
peer is the hub can opt in, so members on its network reach it without the
hub:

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
address in the edge's configuration.
The coordinator then:

- lists each declared name whose address is still free, in the pool and not
  enrolled, to approved members that are not limited themselves, with the
  members on `Members`. The apps' "Add a device" offers those names beside
  an ordinary invitation; choosing one opens an invitation for that name,
  which replaces any invitation still open for it. A name already enrolled
  is not offered, and an invitation for it is refused. Joining and the
  owner's approval are the same as for any device;
- gives a limited address out only to an invitation for its name. The edge's
  own command line can still open one by address, over its root-only socket;
  only it may name an address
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
  reimplemented. Members and machines only read a certificate's fields (its key,
  serial, type, principals, validity and signer) to check what the hub
  handed back and when to renew it.
- **Who asks.** `Hub.Certify` takes an OpenSSH ed25519 public key the
  caller made itself; the private key never leaves the caller. Like every
  `Hub` call it is served on the hub's island address, so the caller is
  known only by the island address its tunnel authenticated:
  - a member by the roster, its principal the DNS label of its roster
    name (`Alice Laptop` signs as `alice-laptop`);
  - a machine by the hub's configuration, which names the hub itself, the
    edge and each declared machine. A machine without a name, or whose
    name is not a DNS label, is not certified.

  A member whose label is a machine's name is not certified at all, so no
  roster name can take a machine's principal.
- **Only root speaks for a machine.** A device is one person's, so any
  process on it may ask for its member's certificate. A machine is shared
  by its users and services, so the hub issues a machine's certificates,
  host and user alike, only to a call from a privileged source port, below
  1024, which only root (or a process holding `CAP_NET_BIND_SERVICE`) can
  bind. A machine's own SSH client dials the hub from a free port between
  512 and 1023 and never falls back to an ephemeral one. Any other
  process on the machine reaches the hub from an ephemeral port and gets
  nothing. This holds while the machine keeps Linux's default
  `net.ipv4.ip_unprivileged_port_start` of 1024.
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
  gets no new certificate, and every machine is told the new
  KRL at once and its sshd refuses the device's certificates from the next
  login (`RevokedKeys`). A machine holds `Hub.WatchRevoked` for that: the
  hub answers it with the list of now, with each later one as soon as it
  counts, and with the same one every 20 s, so that a stream which is silent
  for longer is known to be lost. It ends when the caller is certified no
  more. `Hub.Revoked` gives the same list once.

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
   A door (above) is a port on the edge's own address, used only while the hub
   is silent.
4. It cannot hand a joining device another island: the device takes the
   descriptor only when its digest is the one in the invitation, which the
   inviting device computed from its own copy and which travels out of band.
   Before the device holds the pins, the edge sees only a digest of the
   code, so an observer of that unpinned connection cannot enrol with it.
5. It cannot read, change or invent members' traffic, nor bring it to itself:
   a device's peer for the edge carries only the edge's own address, and the
   tunnel drops everything to it but the gRPC port. While the hub is silent for
   a member, and only then, it may carry packets that this member and another
   sealed for each other. Its word does not make the hub silent: that is
   the member's own link. It can keep a member from finding the hub again after
   the hub's public address changed (6), and so be the carrier for longer than
   it had to.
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
the stream, which costs convenience, not the links already made. While the hub
is gone it can also refuse to carry, and it sees which two members talk through
it, when, how much and from which addresses.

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
- **A hostile carrier over none.** With the hub gone, two members on different
  networks have no other way to each other. The edge learns who talks to whom
  and how much for as long as that lasts, and nothing else.
- **The standby is for a hub that is gone.** A member that alone cannot reach a
  hub that works gets no passage. Else the edge could call for one at any time,
  or a member's bad network could move its traffic to the edge.
- **The edge sees timing.** It relays offers when the direct path is down and
  receives the hub's logs, so it learns when pairs change, never to what.

## Test vectors

`vectors/vectors.json` holds inputs and the outputs they must give, for every
derivation and encoding two parties compute separately: the link keys, the
pair and identity proofs, enrolment's sealing, a call's tag, a rejoin's
proof, the recovery phrase and its seeds, and a network descriptor with its
digest, its request token and its invitation. Byte strings are base64 where
the protocol carries them as base64 and lowercase hex otherwise; a byte
sequence too long to write out is given as a rule, `byte i = f(i) mod 256`.

## Not now

- Reaching the hub's neighbours from outside without the hub. A fixed machine
  behind the hub's router has no address of its own on the internet, so
  devices away from home reach it through the hub (devices at home link to
  it directly when it takes part), and while the hub is down only the local
  network reaches it: it has no link to the edge, and so no passage. A port forwarded to it would give it direct links from
  anywhere; that is left for later.
