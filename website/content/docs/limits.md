---
title: What is missing
section: Trust
order: 10
---

# What is missing

island is young. Expect rough edges and breaking changes. Not there yet:

- an iPhone app;
- a Linux app for anything but x86_64. The `island` command runs on aarch64 too;
- app stores. The signed apps for Android and the Mac are attached to each release,
  and update themselves from there;
- names in the apps while home is silent;
- a way to a fixed machine at home while home itself is down, except from the same
  local network;
- a sign in the app that tells a device behind home from one that is offline, when
  home is silent.

## How it is built

The two servers and the `island` command are written in
[Kelp](https://github.com/purplenoodlesoop/kelp), a young language that compiles to
Go. The app is written in Flutter. The protocol has a specification of its own, with
a wire format and test vectors, so that somebody else could write another
implementation.

```sh
nix flake check        # tests, formatting, virtual machines; on Linux
nix fmt                # format
```
