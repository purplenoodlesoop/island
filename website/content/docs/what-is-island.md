---
title: What island is
section: Start
order: 1
---

# What island is

island connects a handful of machines and your own devices into one private
network. You run all of it. There is no company in the middle, and no account
with anyone.

Three kinds of machine take part:

- **The hub** is a Linux machine at your home, behind a router that forwards
  one UDP port to it. Every device has a WireGuard link to it. It passes traffic
  between devices that cannot reach each other, and it is where names like
  `laptop.island` are answered. These pages call it _home_.
- **The edge** is a rented machine with a fixed public address. It lets devices
  join, and tells them where home is after your provider has changed the address.
- **Members** are your devices: the app on Android, macOS and Linux, or the
  `island` command on any Linux machine.

## Why a rented machine at all

Most homes have an address that changes, so a device that is away needs some way
to find home. The usual ways each cost something:

- a public DNS name publishes your home address;
- a relay sends all your traffic through a data centre;
- a hosted coordinator puts a company between you and your own machines.

With island, home dials the edge and keeps that link. Home signs its address,
the edge passes the signed note on, and devices connect straight to home. The
note is worth something only because home signed it.

## Who decides what

| Question                                 | Who answers it                             |
| ---------------------------------------- | ------------------------------------------ |
| Who belongs to the island?               | A roster, signed on devices that you trust |
| Where is home, and where are the others? | A directory, signed by home                |
| What are the keys between two devices?   | The two devices                            |
| What does the edge decide?               | Nothing                                    |

That last line is the point. The edge is treated as hostile, and
[a page of its own](/docs/the-hostile-edge) says what holds when it is.
