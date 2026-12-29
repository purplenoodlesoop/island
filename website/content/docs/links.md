---
title: How traffic goes
section: Running it
order: 5
---

# How traffic goes

A device has one WireGuard interface. Which way a packet takes depends on what
answers.

**Straight.** Home sees from where each device talks to it, and signs that list.
Two devices that have agreed a key try each other's addresses, those on the same
local network first. Once a handshake comes back, they talk directly.

**Through home.** Until then, and again when the direct link falls silent, home
passes the packets on. A change of network, a device that woke up or a restarted
app is noticed as it happens, and the direct link is looked for again.

**Past the edge.** Only while home itself is silent, and only if you gave the edge
ports for it. That has [its own page](/docs/when-home-dies).

The edge sees none of the first two.

## Fixed machines

A machine that never moves, such as a server beside home, can stay a plain
WireGuard peer of home, declared in its own configuration, with a pre-shared key
that you write there. With `services.island.machine.enable` it also takes direct
links from members on its network, whose keys are agreed and replaced as between
devices.

## Names

Home writes the members' names to `/var/lib/island-names/members`, a line like
`10.20.0.11 laptop.island` for each. Point your resolver at the folder, for example
with dnsmasq's `hostsdir`.

While home answers, the app sends name lookups to home, so whatever your resolver
filters is filtered on the road too. When home goes silent, lookups go back to the
network you are on, so a dead home never takes the internet with it.

## The internet

island carries traffic between your machines. It is no way out to the internet, and
it hides nothing there.
