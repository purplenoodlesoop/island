---
title: What is missing
section: Trust
order: 10
---

# What is missing

island is young, so expect rough edges and breaking changes. These things are
not there yet:

- An iPhone app.
- A Linux app for anything but x86_64. The `island` command runs on aarch64 too.
- App store releases. The signed apps for Android and the Mac are attached to
  each release and update themselves from there.
- Names in the apps while home is silent.
- A way to reach a fixed machine at home while home itself is down, except from
  the same local network.
- A sign in the app that tells a device behind home from one that is offline,
  when home is silent.

## How it is built

The two servers and the `island` command are written in
[Kelp](https://github.com/purplenoodlesoop/kelp), a young language that compiles
to Go. The app is written in Flutter. The protocol has a specification of its
own, with a wire format and test vectors, so that somebody else could write
another implementation.

```sh
nix flake check        # tests, formatting, virtual machines; on Linux
nix fmt                # format
```
