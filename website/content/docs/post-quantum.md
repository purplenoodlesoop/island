---
title: Sealed for later
section: Trust
order: 9
---

# Sealed for later

WireGuard negotiates its keys with Curve25519. Anyone who records the traffic
today and later gets a large quantum computer can undo that. What they cannot
undo is a pre-shared key mixed into the handshake, if that key never crossed
the network in a form they can break.

So island negotiates one with ML-KEM-768 and keeps replacing it:

| Link                   | Key                                                       |
| ---------------------- | --------------------------------------------------------- |
| Device and home        | ML-KEM-768 between the two, every two minutes             |
| Device and device      | The same, every two minutes while they talk directly      |
| Device and the edge    | The same, every two minutes, over a base key from joining |
| Fixed machine and home | The pre-shared key you wrote on both                      |

Joining is also sealed under ML-KEM-768, inside TLS 1.3. The one-time keys are
dropped once they have been used.

## Signatures

Rosters and home's directory are signed twice, with Ed25519 and ML-DSA-65, and
count only when both signatures hold. An attacker has to break both the old
algorithm and the new one.

## Nothing home-made

The tunnel is WireGuard itself: the kernel's on Linux, and WireGuard's own
libraries on Android and macOS. The algorithms come from maintained libraries
and the platform. The derivations are fixed by
[test vectors](https://github.com/purplenoodlesoop/island/tree/main/protocol/vectors)
that both the backend and the app have to match, byte for byte.
