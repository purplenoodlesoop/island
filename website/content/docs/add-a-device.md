---
title: Add a device
section: Start
order: 3
---

# Add a device

Joining takes two steps, and the edge can finish neither alone: the new device
is invited, and then a trusted device signs for it.

## Invite it

Open **Add a device** in the app on an existing member. It shows a QR code and
copies the same invitation as text. For the first device, ask the edge:

```sh
sudo island-coordinator invite
```

An invitation lasts ten minutes, can be used once and carries a digest of your
island's description. The new device fetches the description from the edge and
accepts it only if the digest matches, so the edge cannot hand it another
island.

## Join

On a phone or computer, open the app and scan the code or paste the text. On a
Linux machine without the app:

```sh
wg genkey > key && chmod 600 key
island join 'island:enrol?code=…' --name server \
  --public-key "$(wg pubkey < key)" --network network > membership.json
```

`membership.json` contains the address and keys for the machine's WireGuard
interface. After that, run this as a service so the machine keeps up with home's
address, its neighbours and new keys:

```sh
island follow --network network --interface island \
  --edge-base "$(jq -r .edge.presharedKey membership.json)"
```

## Let it in

While it waits, the new device can reach the edge and nothing else. On a trusted
device, **Your devices** shows it with a fingerprint. Compare that with the one
on the new device, and approve it with your fingerprint, Touch ID or device
code.

Without the app, sign the same roster with a lock key stored in files:

```sh
island roster --trust trust.json --lock ./lock \
  approve --public-key <key> --name server --address 10.20.0.10
```

`trust.json` holds what this machine trusts to begin with: the first lock keys,
the pool and home's address.

## Take it out

Removing a device uses the same signature the other way round. It goes straight
to home, so the edge cannot hold it back, and home drops the device's link at
once.

## A guest

A device can be _limited_: it is declared by name and address in the edge's
configuration (`limited`) and pairs only with home. It never gets a direct
link, sees no neighbours and can invite nobody. What it may reach through home
is your firewall's decision.
