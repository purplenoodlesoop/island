{
  description = "island: a private, post-quantum WireGuard network that its owner runs, with its protocol";

  # Kelp and Go's standard library come compiled from here.
  nixConfig = {
    extra-substituters = [ "https://kelp.cachix.org" ];
    extra-trusted-public-keys = [
      "kelp.cachix.org-1:GgImd5oMm+wrKKQp8CZoYwxRtiYiahs4z9EBu0Wxf9M="
    ];
  };

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixpkgs-unstable";
    core-flake = {
      url = "github:purplenoodlesoop/core-flake/3e5c912f41d931113b1e507e54f2029582bdcd0c";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    # Its inputs stay its own: the programs are then what was tested here, whichever nixpkgs a host
    # has these follow. Kelp builds with one Go, and its core-flake brings that too.
    kelp.url = "github:purplenoodlesoop/kelp/5e7ded4732ffac2fc49ac4fb0621d0a574ab69c8";
    # Oneofs as sealed classes, enums as Dart enums. Follows nothing: its patch
    # is tested with its own pins.
    protoc-gen-dart-adt.url = "github:purplenoodlesoop/protoc-gen-dart-adt";
  };

  outputs =
    {
      self,
      nixpkgs,
      core-flake,
      kelp,
      protoc-gen-dart-adt,
      ...
    }:
    let
      # What another implementation needs too.
      protocol = {
        proto = ./protocol/proto;
        vectors = ./protocol/vectors/vectors.json;
      };
    in
    core-flake.lib.evalFlake {
      specialArgs = {
        inherit
          protoc-gen-dart-adt
          kelp
          nixpkgs
          protocol
          self
          ;
      };

      perSystem.imports = [
        core-flake.nixosModules.tasks
        core-flake.nixosModules.ci
        ./nix/protocol.nix
        ./nix/proto.nix
        ./nix/backend.nix
        ./nix/bundle.nix
        ./nix/fmt.nix
        ./nix/machine-tests.nix
        ./nix/android.nix
        ./nix/macos.nix
        ./nix/release.nix
        ./nix/linux-app.nix
        ./nix/website.nix
      ];

      topLevel = {
        lib = protocol;
        nixosModules = rec {
          island = import ./nixos/module.nix self;
          default = island;
        };
      };
    };
}
