---
title: Set it up
section: Start
order: 2
---

# Set it up

You need a machine at home whose router forwards UDP port 51820 to it, and
another with a public address. The examples use `10.20.0.0/24` for the island
and `203.0.113.10` for the edge; replace them with your own.

Both machines need a WireGuard key pair, plus one pre-shared key for the link
between them:

```sh
wg genkey | tee private.key | wg pubkey
wg genpsk > link.psk
```

Copy `link.psk` to both machines, for example to `/etc/island/link.psk`, where
only root can read it.

## With NixOS

Add the flake and import its module on both machines:

```nix
{
  inputs.island.url = "github:purplenoodlesoop/island";

  outputs = { nixpkgs, island, ... }: {
    nixosConfigurations.edge = nixpkgs.lib.nixosSystem {
      modules = [ island.nixosModules.default ./edge.nix ];
    };
  };
}
```

On the edge:

```nix
services.island.coordinator = {
  enable = true;
  hub = { address = "10.20.0.1"; publicKey = "<hub public key>"; };
  edge = { address = "10.20.0.3"; publicKey = "<edge public key>"; };
  edgeHost = "203.0.113.10";
  pool = { first = "10.20.0.10"; last = "10.20.0.200"; };
  dns = "10.20.0.1";
  hubPresharedKeyFile = "/etc/island/link.psk";
};
```

At home:

```nix
services.island.agent = {
  enable = true;
  coordinator = "10.20.0.3";
  hubAddress = "10.20.0.1";
  edge = { address = "10.20.0.3"; publicKey = "<edge public key>"; };
  pool = { first = "10.20.0.10"; last = "10.20.0.200"; };
  edgePresharedKeyFile = "/etc/island/link.psk";
};
```

The module runs the services, while the host declares the WireGuard interface
(`island` by default) and the link between home and the edge, as with any other
WireGuard setup. Secrets are always paths to files, never values.

The edge listens on TCP port 7443 for devices that join and on UDP port 51820
for WireGuard, so open both to the internet.

## With any other Linux

`nix build .#release` builds `island-agent`, `island-coordinator` and `island`
as standalone binaries, so the machine that runs them needs nothing from Nix.
Tagged releases include them for x86_64 and aarch64, with their SHA-256 sums.

On the edge:

```sh
sudo ./island-coordinator install \
  --hub-address 10.20.0.1 --hub-key <hub public key> \
  --edge-address 10.20.0.3 --edge-key <edge public key> --edge-host 203.0.113.10 \
  --pool-first 10.20.0.10 --pool-last 10.20.0.200 --dns 10.20.0.1 \
  --hub-psk-file /etc/island/link.psk \
  --tunnel-address 10.20.0.3/24 \
  --peer key=<hub public key>,allowed=10.20.0.1/32,psk=/etc/island/link.psk
```

At home:

```sh
sudo ./island-agent install \
  --coordinator 10.20.0.3 --hub-address 10.20.0.1 \
  --edge-address 10.20.0.3 --edge-key <edge public key> \
  --pool-first 10.20.0.10 --pool-last 10.20.0.200 \
  --edge-psk-file /etc/island/link.psk --machine 10.20.0.3=<edge public key> \
  --tunnel-address 10.20.0.1/24 \
  --peer key=<edge public key>,allowed=10.20.0.3/32,endpoint=203.0.113.10:51820,psk=/etc/island/link.psk
```

`install` prompts for anything you leave out, then writes the configuration and
a hardened systemd unit, brings the interface up and starts the service. Private
keys are generated in `/etc/island` on the first run.

## The network's description

Devices need to know your island's keys, its addresses and the edge's
certificate. Write them into one file on the edge in the format of
[`deployment.example.json`](https://github.com/purplenoodlesoop/island/blob/main/mobile/assets/deployment.example.json),
and point the coordinator at it with `network` in the module or `--network` for
`install`. The [README](https://github.com/purplenoodlesoop/island#building-the-apps)
says where each value comes from.

Next: [bring your devices ashore](/docs/add-a-device).
