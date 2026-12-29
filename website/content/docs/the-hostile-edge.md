---
title: The hostile edge
section: Trust
order: 8
---

# The hostile edge

The edge is somebody else's computer. So island is built as if it had already been
broken into. The protocol lists what holds then, line by line, and a change that
weakens one line is a defect, whatever else it brings.

## What it cannot do

- **Change who belongs.** Only a roster signed by your lock keys does. Home and
  every device check it.
- **Learn a key.** Keys between two ends come from ML-KEM-768 between those two.
  Offers and answers carry a proof made from both ends' WireGuard keys, so it
  cannot forge or alter one either.
- **Send a device elsewhere.** Keys, routes and the resolver are pinned on the
  device. Where home and the others are is signed by home.
- **Swap the island.** A joining device checks the description it gets against the
  digest in the invitation, which came from another of your devices.
- **Read your traffic.** While home answers, a device sends the edge nothing but
  its own calls, and drops all that comes from it but the answers. While home is
  silent it may carry packets that two devices sealed for each other.
- **Learn your local networks.** Devices report those to home, over their own
  link, and home tells only members.

## What it can do

- Stop new devices from joining, and hold back what it relays.
- Withhold home's new address when your provider changed it. Devices that are away
  then wait.
- See when two devices renew a key, never the key.
- While home is silent, refuse to carry, or see who talks to whom through it, when
  and how much.

## The tests play it

The machine tests run a real edge, a real home and real devices as virtual
machines. Among other things, the edge there alters the island's description,
delivers a change of keys that only one device signed, adds a forged second
signature, goes silent while home reboots, and carries packets that it then
searches for what was in them.

[Against the edge](https://github.com/purplenoodlesoop/island/blob/main/protocol/SPEC.md#against-the-edge)
is the full list. Did you find a hole? Please use GitHub's private vulnerability
reporting on the repository, not a public issue.
