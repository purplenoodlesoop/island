---
title: Sealed for later
section: Trust
order: 9
---

# Sealed for later

WireGuard agrees its keys on Curve25519. Whoever records the traffic today and
gets a large quantum computer one day can undo that. What they cannot undo is a
pre-shared key that was mixed into the handshake, if that key never crossed the
network in a form they can break.

So island agrees one with ML-KEM-768 and replaces it all the time:

| Link                   | Key                                                       |
| ---------------------- | --------------------------------------------------------- |
| Device and home        | ML-KEM-768 between the two, every two minutes             |
| Device and device      | the same, every two minutes while they talk directly      |
| Device and edge        | the same, every two minutes, over a base key from joining |
| Fixed machine and home | the pre-shared key that you wrote on both                 |

Joining is sealed under ML-KEM-768 as well, inside TLS 1.3. The one-time keys are
dropped once they were used.

## Signatures

Rosters and home's directory are signed twice, with Ed25519 and with ML-DSA-65,
and count only when both signatures hold. An attacker has to break the old kind and
the new one.

## Nothing home-made

The tunnel is WireGuard itself: the kernel's on Linux, WireGuard's own libraries on
Android and macOS. The algorithms come from maintained libraries and from the
platform. The derivations are fixed by
[test vectors](https://github.com/purplenoodlesoop/island/tree/main/protocol/vectors)
that the backend and the app both have to meet, byte for byte.
