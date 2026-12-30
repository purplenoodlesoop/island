---
title: The hostile edge
section: Trust
order: 8
---

# The hostile edge

The edge is somebody else's computer, so island is built as if that machine had
already been broken into. The protocol lists what still holds, line by line,
and any change that weakens one line is a defect, whatever else it brings.

## What it cannot do

- **Change who belongs.** Only a roster signed by your lock keys can do that,
  and home and every device check it.
- **Learn a key.** Keys between two ends come from ML-KEM-768 between them.
  Offers and answers carry a proof made from both ends' WireGuard keys, so the
  edge cannot forge or alter them either.
- **Send a device elsewhere.** Keys, routes and the resolver are pinned on the
  device, and where home and the others are is signed by home.
- **Swap the island.** A joining device checks the description it gets against
  the digest in the invitation, which came from another of your devices.
- **Read your traffic.** While home answers, a device sends the edge only its
  own calls and drops everything from the edge except the answers. While home
  is silent, the edge may carry packets that two devices sealed for each other.
- **Learn your local networks.** Devices report those to home over their own
  link, and home tells only members.

## What it can do

- Stop new devices from joining and hold back what it relays.
- Withhold home's new address when your provider changes it, so devices that
  are away have to wait.
- See when two devices renew a key, though never the key itself.
- While home is silent, refuse to carry packets, or see who talks to whom
  through it, when and how much.

## Testing against a hostile edge

The machine tests run a real edge, a real home and real devices as virtual
machines. Among other things, the edge in those tests alters the island's
description, delivers a change of keys signed by only one device, adds a forged
second signature, goes silent while home reboots, and searches the packets it
carries for their contents.

The full list is in
[Against the edge](https://github.com/purplenoodlesoop/island/blob/main/protocol/SPEC.md#against-the-edge).
If you find a hole, please use GitHub's private vulnerability reporting on the
repository rather than a public issue.
