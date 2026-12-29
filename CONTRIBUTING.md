# Contributing

Thanks for taking an interest in island.

- **Bugs and ideas:** open an issue. For anything that touches the security
  model, read "Against the edge" in the protocol's
  [SPEC.md](protocol/SPEC.md) first; a change that weakens one of those guarantees is a defect, whatever it adds.
- **Security problems:** please do not open a public issue. Use GitHub's
  private vulnerability reporting on this repository instead.
- **Pull requests:** keep them small and focused, and make sure
  `nix flake check` passes. Run `nix fmt` before committing.
- **Design changes:** update DESIGN.md in the same pull request, so the
  design and the code never disagree.
- **Protocol changes** (the wire format, what a party does or trusts) change
  [protocol/SPEC.md](protocol/SPEC.md), and the `.proto` or the vectors with
  it, in the same pull request as the programs. Say whether peers on the old and
  the new version still talk.
- **The wire format only grows.** Field numbers are never reused or renumbered,
  and a removed field is reserved.
- **Vectors come from two implementations.** A new or changed vector is computed
  by one and checked by a second, independent one (another language or library),
  and the pull request says which.
- **No private data:** never commit real addresses, keys, hostnames or a
  filled-in `mobile/assets/deployment.json`. Tests and examples use private or
  documentation address ranges and invented names.

## Writing the backend

As you write, `nix build -L .#check` shows the errors of all modules, and
`nix build -L .#test.Island.ChainTest` runs the tests of one. `nix fmt`
formats. Nix sees only what git knows, so `git add` a new file. Everything in `backend/Island/` compiles on a Mac as well;
`backend/Linux/` and the programs there do not, so there `.#check` has errors
about them. With a Linux machine as a builder, a Mac checks all with
`nix build -L .#legacyPackages.x86_64-linux.check`. How the code is written is in
[DESIGN.md](DESIGN.md#how-the-backend-is-written), and what Kelp made hard goes
to [backend/FINDINGS.md](backend/FINDINGS.md).

A machine test is `nix build .#checks.x86_64-linux.island-vm`. The checks have the
everyday build of the programs, and a clock that runs five times as fast where a test
waits for WireGuard (`nix/fast-clock.nix`). Every night the workflow `Machines` runs them
with the installed programs on the real clock
(`.#installed.x86_64-linux.island-vm`); by hand also many times over.

A run of the CI takes about three minutes. A new check that takes longer gets a job of
its own (`job`, or `jobs` in `nix/backend.nix`), and `nix run .#generate` writes the workflow.

By contributing you agree that your work is released under the
[MIT License](LICENSE).
