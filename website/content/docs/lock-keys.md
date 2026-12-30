---
title: Keys that need you
section: Running it
order: 4
---

# Keys that need you

Who belongs to the island is written in a **roster**: every member with its
name, key and address, and the keys that may change the roster. Those are the
**lock keys**, which live on devices you trust.

A lock key signs only after you confirm each signature in person:

| Device  | Where the key is             | What it asks for                             |
| ------- | ---------------------------- | -------------------------------------------- |
| Mac     | the keychain                 | Touch ID or the password                     |
| Android | the keystore                 | a fingerprint or the device code             |
| Linux   | a root helper, never the app | your password or fingerprint, through polkit |

Each roster names the digest of the one before it. Home and every device walk
that chain from a key they were given at the start, and refuse a roster that
does not fit. The edge stores rosters and hands them on, but cannot make one.

## Two to change the keys

One trusted device admits or removes other devices. Changing _which devices are
trusted_, or replacing the island's description, takes two. The change waits
until the second device has seen what it does and signed it too.

## The recovery phrase

If you have only one trusted device, or lose one, a phrase of 24 words does what
a second device would. Set it up under **Your devices**, _Recovery phrase_, and
write the words down, because no device keeps them.

Without an app, run:

```sh
island lock-keygen --recovery --out recovery --name recovery
```

This writes the words to `recovery/phrase` and only the public half beside them.
Trust that half with `island roster trust-lock --key recovery --recovery`, move
the words somewhere safe, and delete the file.

## Turn it on

An island without lock keys lets in every device that holds a good invitation,
and trusts the edge for it. To change that, give both servers your first lock
key: `lockKeys` in the module, or `--lock-key` for `install`.
