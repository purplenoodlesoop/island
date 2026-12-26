{
  config,
  kelp,
  protocol,
  pkgs,
  protoc-gen-dart-adt,
  ...
}:
let
  tools = kelp.packages.${pkgs.stdenv.hostPlatform.system};

  protoSource = protocol.proto;

  protoFiles = "island/v1/island.proto";

  proto-dart =
    pkgs.runCommand "island-proto-dart"
      {
        nativeBuildInputs = [
          pkgs.protobuf
          protoc-gen-dart-adt.packages.${pkgs.stdenv.hostPlatform.system}.default
        ];
      }
      ''
        mkdir -p "$out"
        protoc --dart_out=grpc:"$out" -I ${protoSource} ${protoFiles}
      '';

  proto-kelp =
    pkgs.runCommand "island-proto-kelp"
      {
        nativeBuildInputs = [
          pkgs.protobuf
          tools.kelp
          tools.protoc-gen-kelp
        ];
      }
      ''
        protoc -I ${protoSource} --kelp_out=. --kelp_opt=types=${../backend/Island/Wire.types} ${protoFiles}
        kelp fmt Island/V1/Island.kelp
        mkdir -p "$out"
        cp Island/V1/Island.kelp "$out/Wire.kelp"
      '';
in
{
  flake.packages = { inherit proto-dart proto-kelp; };

  # The backend's messages are committed, so that Kelp's own commands work in backend/.
  flake.output.checks.messages-check = pkgs.runCommandLocal "messages-check" { } ''
    diff -u ${../backend/Island/Wire.kelp} ${proto-kelp}/Wire.kelp || {
      echo "the protocol's messages changed: nix run .#codegen" >&2
      exit 1
    }
    touch $out
  '';

  tasks.codegen = {
    description = "Write the generated protobuf code into the tree: the backend's, which is committed, and the app's, for editors";
    body = ''
      set -euo pipefail
      cd "$(${pkgs.git}/bin/git rev-parse --show-toplevel)"
      install -m 644 ${config.flake.packages.proto-kelp}/Wire.kelp backend/Island/Wire.kelp
      rm -rf mobile/lib/gen
      mkdir -p mobile/lib/gen
      cp -r ${config.flake.packages.proto-dart}/. mobile/lib/gen/
      chmod -R u+w mobile/lib/gen
    '';
  };
}
