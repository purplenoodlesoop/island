# When home dies

Home is the hub: every member's traffic goes through it unless two have a direct link, it answers
names, and it signs the directory. When it is gone, members on different networks lose each other.
The edge has a public address and stays up, so it stands in. It is still a rented machine that the
[threat model](../protocol/SPEC.md#against-the-edge) takes for hostile, so it stands in as a *carrier*
and never as a second hub.

## What it does

A member's WireGuard already has a session of its own with each other member, on a pre-shared key that
the two agreed through ML-KEM-768. While home is silent the edge carries the packets *of that session*
from one to the other, as they are. There is no WireGuard on the way that ends at the edge: what a
member seals, only the other member opens.

- **Passages.** For each pair of members the edge opens two UDP ports on its public address, one for
  each end. What one sends to its port goes out of the other's port to where the other sends from.
  WireGuard on the devices sees an endpoint like any other.
- **Doors.** The edge names each member its ports on the stream that it holds anyway
  (`WatchMembersResponse.doors`: a member's key and a port, and nothing else). Older versions skip the
  field.
- **Keys go on.** The pair replaces its key every two minutes, by offers that the edge relays and that
  both ends prove to each other, as it did before.

## What it sees, and what it never does

It sees which two members talk, when, how much, and from which addresses. Before, it saw the
addresses and the times of pairings, not the traffic. This is the price of the standby, and it is
paid only while home is silent. It can also drop packets or open no passages, and then members are
where they would be without it.

Whatever the edge does:

1. **It reads and changes nothing.** It has no key of any pair. Recorded packets stay sealed against a
   quantum computer later, as on every other link.
2. **It signs no roster and admits nobody.** It has no lock key and no key of home's. A device joins
   when a trusted device signs for it, as ever.
3. **It cannot send a device elsewhere.** A door is a number. The address is the one where the
   device's own link to the edge is, whose key is pinned.
4. **It cannot begin.** A member uses a door only when its own link to home has had no handshake for
   three minutes, whatever the edge says. While home answers, doors mean nothing. What it can do is
   what it always could: withhold the note with home's new address after the provider changed it.
   Members that are away then do not find home, and the edge stays their carrier for as long.
5. **It reaches no member itself.** The filter in every tunnel stays: from the edge's island address
   come only answers from the coordinator's port. The passages lie outside the tunnel.
6. **A stranger gets nothing out of it.** A passage takes packets only from the two addresses where
   WireGuard has just authenticated its two members, and sends only to those. It answers nothing.

## Finding it, and going back

Nobody elects anything. The edge and each member look at their own link to home.

| | the edge | a member |
|---|---|---|
| home silent for 3 minutes | opens passages between the members it hears | looks for those that it has no direct link with behind their doors |
| home is heard again | opens no new ones, and closes all after 3 minutes | at that moment gives up every link through the edge; traffic goes through home |

Direct links stay as they are throughout. On one local network, neighbours try each other there first.
After a restart the edge hears nobody, so nothing is open until members have a link to it again.

**Two hubs at once cannot be.** The edge takes no traffic for the island's addresses, gives no
address, name or route, and decides nothing, so there is nothing to disagree about with home. The
worst that happens is that one of two members hears home some seconds before the other. Until the
other does, packets between the two are dropped, and then both go through home.

## Names, services and machines

- **Names** do not come from the edge: a resolver there could send a name anywhere. The names are in
  the roster, which lock keys signed and every member holds. `island follow --names <file>` keeps them
  in a file for the machine's own resolver, in the form that home writes for its own
  (`<address> <name>.<domain>`). What changes in the roster comes through the edge and is verified
  before it is a name. The apps do not answer names yet; their list has every device's address.
- **Services** on members go on, at the same addresses. Those on home are gone with it. Those that only
  home's resolver knows by name are reached by address.
- **Fixed machines** have no link to the edge and hold no keys with it, so they have no passage. On the
  same local network their direct links go on.
- **Limited members** pair with home alone. They have no passage and wait for home.
- **The edge's own services** stay closed to the island, as the filter has it.

## Turning it on

It is off until the edge gets public UDP ports for it, two for each pair of members:
`services.island.coordinator.standby = { first = 7500; last = 7699; };` or `install --standby
7500-7699`. When there are more pairs
than ports, the rest wait for home.

`island-standby-vm` plays it: two members behind routers of their own, a home that is switched off and
on again.
