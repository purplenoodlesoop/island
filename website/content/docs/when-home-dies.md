---
title: When home dies
section: Running it
order: 6
---

# When home dies

Power goes, a disk fails, or the provider digs up the street. Devices with a
direct link keep it, while the others have lost the machine that passed their
packets on.

The edge can stand in for home as a carrier, never as a second home: it passes
the packets of the WireGuard link that two devices already have with each other,
as they are. What one device seals, only the other opens, and the edge has no
key to that link.

## What happens

1. A device that has not heard from home for three minutes looks for its
   neighbours behind the edge. It judges that by its own link, whatever the edge
   says.
2. The edge gives each pair of devices two UDP ports, one for each end, and
   forwards between them. It takes packets only from the addresses where it has
   just heard those two devices, and answers nobody else.
3. The two devices go on replacing their post-quantum key every two minutes.
4. At its first handshake with home, a device leaves the edge. Three minutes
   after home is back, the edge closes all the ports.

Nobody votes, and nobody has to switch anything back.

## What it does not do

- The edge admits nobody, signs nothing and resolves no names.
- Devices cannot reach what runs at home, since that is what died, nor fixed
  machines that have no link to the edge.
- A limited device waits for home.

There is a cost: while home is dark, the edge sees which two devices talk
through it, when and how much.

## Names in the meantime

The names are in the roster, which every member holds. On a Linux member,

```sh
island follow --names /var/lib/island-names/members …
```

keeps them in a file for the machine's own resolver, so `laptop.island` works
without home. The apps show every device with its address, but resolve no names
while home is silent.

## Turn it on

It is off until the edge has public UDP ports for it, two for each pair of
devices. Ten devices make 45 pairs, so they need 90 ports:

```nix
services.island.coordinator.standby = {
  first = 7500;
  last = 7699;
};
```

The module opens them in the firewall. Elsewhere, install with
`--standby 7500-7699` and open them yourself.

[The design](https://github.com/purplenoodlesoop/island/blob/main/docs/standby.md)
says why it is so and not otherwise.
