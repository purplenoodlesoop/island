<p align="center"><img src="mobile/linux/island.png" width="128" alt="The island icon: a pixel palm on an island over green waves"></p>

<h1 align="center">island</h1>

<p align="center">A small, private WireGuard network that you run entirely yourself.</p>

island connects a handful of machines and your own devices (laptops, phones, a
server or two) into one network. There is no hosted coordinator and no account
with anyone, and the keys protecting your devices' traffic are post-quantum
and short-lived. The one public machine it needs, the *edge*, is treated as
hostile: it helps devices find each other, but can neither read nor redirect
their traffic.

<p align="center"><img src="docs/app-home.png" width="300" alt="The island app: connected to home, listing every machine with its island address"></p>

## Get the app

| | |
|---|---|
| Mac | [island-macos.zip](https://github.com/purplenoodlesoop/island/releases/latest/download/island-macos.zip), notarised by Apple |
| Android | [island-android-arm64.apk](https://github.com/purplenoodlesoop/island/releases/latest/download/island-android-arm64.apk) |
| Linux, x86_64 | [island-linux-app-x86_64](https://github.com/purplenoodlesoop/island/releases/latest/download/island-linux-app-x86_64), one file: `chmod +x`, then `sudo ./island-linux-app-x86_64 tunneld install` |

The Mac and Android apps update themselves. For the machines that run the
network, start with the [quick start](#quick-start).

## Why

Most home networks sit behind an address that changes, so devices away from
home need some way to find it. The usual answers each cost something:

- a public DNS name for home publishes your home address;
- relaying everything through a rented server sends your traffic through
  someone else's data centre;
- a hosted coordinator puts a company and an account between you and your own
  machines.

island takes a different route. A rented machine with a fixed address (the
edge) keeps a WireGuard link that the hub at home dials, so the edge always
knows the hub's current address without anyone publishing it. The hub signs
that address into a directory, the edge passes it on, and devices connect
straight to the hub. As long as the hub is up, the edge carries only a few
control messages.

## How it works

![Devices talk to the hub directly; the edge only carries control messages](docs/architecture.svg)

There are three roles:

- **The hub** (`island-agent`) sits at home behind an ordinary router that
  forwards one UDP port to it. Every device peers with it. It forwards traffic
  between devices, answers `<name>.island` lookups, and signs a *directory* of
  where each member, and the hub itself, can be reached.
- **The edge** (`island-coordinator`) has a fixed public address. It enrols
  new devices and relays signed rosters, key offers and the hub's directory.
  Devices reach it over a WireGuard peer limited to the edge's own address.
  When the hub dies, it can carry packets that two members have sealed for
  each other until the hub is back.
- **Members** are your devices: the app on Android, macOS and Linux, or the
  `island` command on any Linux machine. Each keeps one WireGuard interface
  with the hub as its main peer. Two members that have agreed a key talk
  directly; otherwise their traffic goes through the hub.

Who belongs is decided by a **roster** signed with **lock keys** that live on
your trusted devices, each signature confirmed with Touch ID, a fingerprint or
the device code. Changing the lock keys takes two trusted devices, or a
24-word recovery phrase that never lives on a device.

Every WireGuard link of your devices mixes in a pre-shared key agreed through
ML-KEM-768 and replaced every two minutes, so traffic recorded today cannot be
decrypted later with a quantum computer. A fixed machine that stays a plain
WireGuard peer keeps the pre-shared key you gave it. Rosters and the directory are signed with both
Ed25519 and ML-DSA-65.

The protocol is in [protocol/](protocol), where [SPEC.md](protocol/SPEC.md)
says what every party does and may trust; [DESIGN.md](DESIGN.md) describes how
the programs here do it.

## Security model

island assumes the edge may be hostile, because it is usually a rented
machine. Whatever the edge does:

1. **It cannot change who is a member.** Only a roster signed by trusted lock
   keys can admit a device, remove one or change the lock keys, and both the
   hub and every device check it.
2. **It cannot learn your keys.** Keys for a link, either with the hub or
   between two devices, come from ML-KEM between the two ends. Offers and
   answers are authenticated with a key derived from both ends' WireGuard
   keys, which the edge never holds, so it cannot forge or alter them either.
3. **It cannot point a device anywhere else.** Keys, routes and DNS come from
   the network descriptor, which is built into a pinned app; any other device
   accepts it only when its digest matches the one in the invitation.
   Endpoints come only from the hub's signed directory.
4. **It cannot read your traffic.** A device's peer for the edge covers only
   the edge's own address, and the tunnel drops everything from it except
   replies on the coordinator's port. The edge may carry packets for a device
   only while that device has not heard from the hub for three minutes, and
   those packets are sealed between that device and another with keys the edge
   never has.
5. **It cannot keep a link down for long.** While a link works, devices re-key
   straight with the hub, and the hub keeps what it needs on its own disk. The
   one exception is when the hub's public address changes: devices learn the
   new address only through the directory the edge relays, so if the edge
   withholds it they wait.
6. **A member cannot act for another.** The hub ties every call to the address
   that WireGuard authenticated, and every key offer to that member's key.

What the edge *can* do is stop enrolling devices and stop relaying updates.
That costs convenience, never the links you already have. It also sees when
pairs re-key, though never the keys; while the hub is gone, it sees which
devices talk through it and how much.

### When the hub dies

Give the edge some public UDP ports and it stands in: members that have no
direct link reach each other through it, still end-to-end and post-quantum,
and return to the hub by themselves once it comes back. Meanwhile it admits
nobody and answers no names. On NixOS, set
`services.island.coordinator.standby = { first = 7500; last = 7699; };`;
elsewhere pass `install --standby 7500-7699`, allowing two ports for each pair
of members. [docs/standby.md](docs/standby.md) has the whole of it.

## Quick start

You need two Linux machines: a **hub** at home (with UDP port 51820 forwarded
to it) and an **edge** with a public address. The examples use `10.20.0.0/24`
for the island and `203.0.113.10` for the edge; pick your own.

### NixOS

Add the flake and import its module:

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

On the hub:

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

The module runs the services; the WireGuard interface (`island` by default)
and the link between hub and edge are declared by the host, as with any other
WireGuard setup. Secrets are always passed as paths to files, never as values.
See `nixos/module.nix` for every option.

### Any Linux

`nix build .#release` produces three single-file programs for the Linux
machine's architecture (`island-agent`, `island-coordinator` and `island`)
that need no libraries and nothing from Nix on the machine that runs them.
Each tagged release attaches these binaries for x86_64 and aarch64 Linux,
along with the `island` command for Apple silicon Macs, the signed Mac and
Android apps, the x86_64 Linux app, and their SHA-256 sums. Running `install`
writes a configuration and a hardened systemd unit, brings up the WireGuard
interface and starts the service.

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

On the hub:

```sh
sudo ./island-agent install \
  --coordinator 10.20.0.3 --hub-address 10.20.0.1 \
  --edge-address 10.20.0.3 --edge-key <edge public key> \
  --pool-first 10.20.0.10 --pool-last 10.20.0.200 \
  --edge-psk-file /etc/island/link.psk --machine 10.20.0.3=<edge public key> \
  --tunnel-address 10.20.0.1/24 \
  --peer key=<edge public key>,allowed=10.20.0.3/32,endpoint=203.0.113.10:51820,psk=/etc/island/link.psk
```

The private keys live in `/etc/island/coordinator.key` and
`/etc/island/agent.key`, and are created on first run if missing. Pass
`--lock-key <directory>` (created with `island lock-keygen`) to turn on
lockdown, so that only devices admitted by a signed roster become members. For
an island with no app to set up a recovery phrase, `island lock-keygen
--recovery` creates one instead. Trust its directory with `island roster
trust-lock --key <directory> --recovery` (never with `--lock-key`), store the
words from its `phrase` file somewhere safe, and delete the file.

To add a Linux machine as a member, open an invitation on the edge or copy
one from an app, and join with it:

```sh
sudo island-coordinator invite            # prints the invitation and a QR code
island join 'island:enrol?code=…' --name server \
  --public-key "$(wg pubkey < key)" --network network > membership.json
```

`join` fetches the island's network descriptor from the edge, accepts it only
when its digest matches the one in the invitation, saves it to `network`, and
enrols over TLS pinned to the certificate named in the descriptor. Then run
`island follow --network network` as a service, so the machine keeps up with
the hub's address, its neighbours, key rotation and every approved change to
the descriptor. `island roster` reads, verifies and signs roster changes from
the command line, and `island network` proposes and approves a new descriptor.

To change the descriptor later, for a new machine or a new edge certificate,
edit the edge's `network` file and restart the coordinator. The coordinator
offers the new version, which takes effect on every device once approved by
two devices that can approve (or the recovery phrase) on Your devices, or with
`island network propose` and `approve`.

### SSH from an Android phone

The app keeps an island SSH certificate in Termux, so `ssh server` works
there with nothing to confirm. Set it up once on the phone:

1. Install Termux from F-Droid and run `pkg install openssh` in it.
2. Add `allow-external-apps = true` to `~/.termux/termux.properties`.
3. In Android's settings for island, allow "Run commands in Termux
   environment".

The key is created in Termux and never leaves it, and the app renews the
certificate by itself. Until all three steps are done, the app's home screen
says which one is missing.

## Building the apps

The app is a single Flutter project in `mobile/` covering Android, macOS and
Linux. Built as it stands, it produces the public app: it knows no island in
advance and joins one through an invitation, whose digest pins the network
descriptor fetched from the edge. The edge serves that descriptor from a file
in the same format as `mobile/assets/deployment.json`; point the coordinator
at it with `network` in the NixOS module or `--network` for `install`.

To pin a build to your island instead, so that it refuses others and can join
with four digits from the start, copy the example and fill it in:

```sh
cp mobile/assets/deployment.example.json mobile/assets/deployment.json
```

| Field | Where it comes from |
| --- | --- |
| `host`, `port` | The edge's public address and enrolment port (7443) |
| `certificate` | `/var/lib/island/enrolment.crt` on the edge |
| `edgeKem` | `/var/lib/island/enrolment-kem/kem.pub` on the edge, base64 |
| `hubKey`, `edgeKey` | The WireGuard public keys of hub and edge |
| `hubAddress`, `edgeAddress`, `prefix`, `poolFirst`, `poolLast` | Your island's addresses |
| `hubSigning` | `/var/lib/island-agent/signing/*.pub` on the hub, base64 |
| `machines` | Fixed machines the island should show and route to |
| `lockKeys`, `minRosterVersion`, `rosterDigest` | Lockdown pins; leave empty to start |

`deployment.json` is ignored by git, so your values stay out of the
repository. Use the same file as the edge's descriptor so that pinned and
public builds agree on its digest. A pinned build saves its descriptor if it
does not have one yet, so a public build installed over it later with the same
signing key keeps the island. Once a descriptor is saved, a rebuilt file that
differs is offered for approval rather than taken automatically.

To publish your own build under another name, set `ISLAND_APP_ID` and
`ISLAND_APP_NAME` for any of the tasks below. `ISLAND_APP_ID` sets the Android
application ID and the Mac bundle identifier (by default
`org.purplenoodlesoop.island`, with `.tunnel.system` appended for the Mac's
network extension); `ISLAND_APP_NAME` sets the displayed name (by default
`island`, using letters, digits and spaces). The Mac tasks write both values
into `mobile/macos/Flutter/ephemeral/Identity.xcconfig`, which a later plain
Xcode build keeps using until `flutter clean`. A build with its own ID does
not update itself unless you also set `ISLAND_UPDATES` to the address hosting
its signed update files, `ISLAND_UPDATE_PUSH` to the
[push service](https://github.com/purplenoodlesoop/molt#running-the-push-service)
that announces them, and `ISLAND_UPDATE_KEY` to the digest of the keys that
sign them.

- **Android:** `nix run .#apk` builds a release APK in Nix's sandbox and writes
  `mobile/build/island.apk`. It requires x86_64 Linux, which on a Mac means a
  remote builder. Set `SIGNING` to a folder with `keystore.jks` and `password`
  to sign with your own key; without it, the task creates one that can update
  only what it signed itself.
- **macOS:** Run `nix run .#macos-app` on a Mac with Xcode. Because the VPN
  runs as a Network Extension system extension, it must be signed by an Apple
  developer team, so set `ISLAND_DEVELOPMENT_TEAM` to your team ID. This
  development build runs from `/Applications` on Macs registered with that
  team, and Xcode creates its development profiles using the Apple account in
  Xcode's settings. To build `mobile/build/macos/island-macos.dmg` for any
  Mac, run `nix run .#macos-release`; see
  [Releasing the Mac app](#releasing-the-mac-app).

  On first start, macOS asks once to allow island's network extension under
  System Settings, General, Login Items & Extensions, Network Extensions (or
  Privacy & Security on macOS 13 and 14). The app tells you when it is waiting
  for this and opens the pane.
- **Linux:** `nix run .#linux-app` builds a single self-extracting file,
  `mobile/build/linux/island-linux-x86_64-linux`, containing the app, its
  libraries and the `island` command. The tunnel, the app's keys and secrets,
  and this device's lock key live with a root helper, `island tunneld`:

  ```sh
  sudo ./island-linux-x86_64-linux tunneld install   # then log in again
  ./island-linux-x86_64-linux desktop                # add it to the menu
  ./island-linux-x86_64-linux
  ```

  Only members of the `island` group can reach the helper, and every lock-key
  signature asks polkit for the user's password or fingerprint. On NixOS, set
  `services.island.tunnel.enable` and list the users instead. The camera
  scanner reads `v4l2src`, or another GStreamer source named in
  `ISLAND_CAMERA`.

## Development

Everything goes through the flake:

```sh
nix flake check        # the backend's tests, formatting, VM tests; on Linux
nix fmt                # format
nix run .#generate     # write all generated code
nix build -L .#check   # the errors of all of backend/; on Linux
nix build -L .#test.Island.ChainTest   # the tests of one module
nix run .#website-dev  # the site, as you write it
nix run .#deps         # after an import in backend/ that needs a Go module
(cd mobile && flutter test)
```

The NixOS VM tests start an edge, a hub and members, move the hub to a new
address mid-test, enrol devices, play a hostile edge, and check that the
single-file programs work without Nix.

The backend is written in [Kelp](https://github.com/purplenoodlesoop/kelp), a
pure functional language that compiles to Go. Kelp is young, so the flake pins
the compiler that these sources need.

### Releasing the Mac app

`nix run .#macos-release` signs and notarises through the Apple account that
Xcode is signed in to (Xcode, Settings, Accounts), so there are no profiles
or passwords to maintain by hand. Once, under Certificates, Identifiers &
Profiles, Identifiers, give `org.purplenoodlesoop.island` (or your
`ISLAND_APP_ID`) the **Network Extensions** and **System Extension**
capabilities, and give `org.purplenoodlesoop.island.tunnel.system` (your ID
with `.tunnel.system`) the **Network Extensions** capability. Xcode creates
the Developer ID profiles itself and submits the app to Apple's notary
service with the same account:

```sh
ISLAND_DEVELOPMENT_TEAM=<TEAM_ID> nix run .#macos-release
```

It prints the path to `mobile/build/macos/island-macos.dmg`. Aside from
allowing the network extension once, a user only has to open the disk image,
drag island to Applications and launch it. An earlier development build is
replaced in place: the app removes its old VPN configuration and creates the
new one, while keeping its keys, membership and lock key.

### Releasing an update

The Android and Mac apps update themselves with
[molt](https://github.com/purplenoodlesoop/molt). Any open app, and on Android
the service holding the tunnel, listens to the push service at
`updates.yakov.codes` for a document signed with two keys, Ed25519 and
ML-DSA-65, and installs nothing that such a document does not name. The
signing keys live on the releaser's Mac and never in CI, so an update goes out
in three steps:

1. Push the tag; CI builds the release with the signed APK.
2. Run `nix run .#macos-release` from the same commit.
3. Run `nix run .#publish-update`, which signs both builds as updates, uploads
   the Mac app (`island-macos.zip`) and the update documents, and hands the
   documents to the push service. It reads the keys from `MOLT_KEYS` (by
   default `~/.config/molt/keys`). Running it again does no harm, and passing
   a folder instead of the release shows what it would put there without
   telling anyone.

No app sees the new release until the third step, and every open app sees it
right afterwards. Nobody has to tap: a Mac applies it once left alone for ten
minutes, and a phone on Android 12 or later once island is not on screen. A
phone has to allow island to install apps once, prompted at the first tap on
"Update to". Apps up to 0.5.1 check for the documents beside the release every
half hour instead, so those documents continue to be uploaded there. A tag
such as `v0.6.0-rc.1` is never the newest release, so it reaches nobody by
itself.

| Path | What it is |
| --- | --- |
| `backend/` | Kelp: the coordinator, the hub agent and the `island` CLI |
| `mobile/` | Flutter: the app for Android, macOS and Linux |
| `website/` | The site and its documentation, a package of static files |
| `nix/` | Builds, checks and tasks, one file per concern |
| `nixos/module.nix` | The NixOS modules: coordinator, agent and the app's tunnel helper |

## Status and limits

island is young, so expect rough edges and breaking changes. A few things are
not done yet:

- no iOS app;
- the Linux app is built for x86_64 only;
- a fixed machine behind the hub's router is reached through the hub, and
  only from the local network while the hub is down;
- while the hub is down, the apps show every device and its address, but
  answer no `.island` names (though `island follow --names` does);
- the app cannot yet tell a device reached through the hub from one that is
  offline;
- no app stores: the apps come from the releases here, and update themselves on
  Android and the Mac.

## License

MIT. See [LICENSE](LICENSE).
