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
    core-flake.url = "github:purplenoodlesoop/core-flake";
    # How the app updates itself, and the program that signs its updates.
    molt = {
      url = "github:purplenoodlesoop/molt";
      inputs.core-flake.follows = "core-flake";
      inputs.nixpkgs.follows = "core-flake/nixpkgs";
    };
  };

  outputs =
    inputs:
    inputs.core-flake.lib.project {
      inherit inputs;
      parts = [
        ./nix/backend.nix
        ./nix/app.nix
        ./nix/linux-app.nix
        ./nix/macos.nix
        ./nix/release.nix
        ./nix/machine-tests.nix
        ./nix/website.nix
      ];
      nixos = ./nixos/module.nix;
      ci = {
        branches = [
          "ticket-*"
          "proof-*"
        ];
        signing = {
          keystore = "ISLAND_KEYSTORE_BASE64";
          password = "ISLAND_KEYSTORE_PASSWORD";
        };
      };
      flake = {
        # What another implementation needs too.
        lib = {
          proto = ./protocol/proto;
          vectors = ./protocol/vectors/vectors.json;
        };
        installed = import ./nix/installed.nix inputs;
      };
    };
}
