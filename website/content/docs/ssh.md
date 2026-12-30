---
title: SSH without copied keys
section: Running it
order: 7
---

# SSH without copied keys

A device logs in to your machines as the member it is on the island. Home is
the certificate authority: it knows from the tunnel who is asking, takes the
name from the roster, and has OpenSSH's own `ssh-keygen` sign a certificate.
Machines trust that authority and read no `authorized_keys` at all.

On a NixOS machine:

```nix
services.island.ssh = {
  enable = true;
  hub = "10.20.0.1";
  access.alice = [ { principal = "alice-laptop"; } ];
};
```

`alice-laptop` is the member _Alice Laptop_. An entry can also force a command
or name the addresses it may come from.

- A certificate lasts seven days and is renewed halfway through, so home may be
  away for days.
- When you remove or rename a device, each machine that reaches home refuses its
  certificates within about ten seconds.
- Machines have certificates of their own, so there is no unknown host to confirm.

On a Mac, the app keeps the key, the certificate and the list of hosts in
`~/.ssh/island`, and `ssh server` works. On Android, the key lives in Termux.
Install Termux from F-Droid with its `openssh`, set `allow-external-apps = true`
in `~/.termux/termux.properties`, and allow island to run commands there. The
app names whichever step is missing.
