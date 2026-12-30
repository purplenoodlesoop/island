---
title: How traffic goes
section: Running it
order: 5
---

# How traffic goes

Each device has one WireGuard interface, and the route a packet takes depends on
what answers.

**Straight.** Home sees where each device talks to it from and signs that list.
Two devices that have agreed a key try each other's addresses, starting with
those on the same local network. Once a handshake comes back, they talk
directly.

**Through home.** Until then, and again when the direct link falls silent, home
passes the packets on. When the network changes, a device wakes up or the app
restarts, island notices as it happens and tries for a direct link again.

**Past the edge.** Traffic goes this way only while home itself is silent,
and only if you gave the edge ports for it. That has
[its own page](/docs/when-home-dies).

The edge sees no traffic on the first two routes.

## Fixed machines

A machine that never moves, such as a server beside home, can stay a plain
WireGuard peer of home, declared in its own configuration with a pre-shared key
you write there. With `services.island.machine.enable`, it also accepts direct
links from members on its network, with keys agreed and replaced just as they
are between devices.

## Names

Home writes the members' names to `/var/lib/island-names/members`, with a line
like `10.20.0.11 laptop.island` for each. Point your resolver at the folder, for
example with dnsmasq's `hostsdir`.

While home answers, the app sends name lookups to home, so whatever your
resolver filters is filtered on the road too. When home goes silent, lookups go
back to the network you are on, so a dead home never takes the internet with it.

## The internet

island carries traffic between your machines. It is not a route out to the
internet, and it hides nothing there.
