{
  lib,
  haskellPackages,
  openssl,
  rpc,
  protoHs,
  runCommandLocal,
}:
# The packages build without shared libraries, so GHC compiles each module
# once instead of also as a .dyn_o. GHC's interpreter still needs dynamic code
# for whatever a splice runs or imports, so the build fails unless:
# - a module with splices imports no module of its own component (the
#   *Service modules, the hedgehog groups that call discover),
# - a splice runs no code from island-core or island-proto, and
# - TemplateHaskell is enabled by a LANGUAGE pragma, never in a .cabal file,
#   where Cabal would compile the whole component dynamically again.
let
  inherit (lib.fileset) toSource unions;

  coreSource = toSource {
    root = ../backend/core;
    fileset = unions [
      ../backend/core/island-core.cabal
      ../backend/core/src
      ../backend/core/test
    ];
  };

  corePackage =
    {
      mkDerivation,
      base,
      base16-bytestring,
      base64-bytestring,
      bytestring,
      containers,
      crypton,
      extra,
      hedgehog,
      memory,
      text,
    }:
    mkDerivation {
      pname = "island-core";
      version = "0.1.0.0";
      src = coreSource;
      doHaddock = false;
      enableLibraryProfiling = false;
      enableSharedLibraries = false;
      libraryHaskellDepends = [
        base
        base16-bytestring
        base64-bytestring
        bytestring
        containers
        crypton
        extra
        memory
        text
      ];
      testHaskellDepends = [
        base
        base16-bytestring
        base64-bytestring
        bytestring
        containers
        crypton
        hedgehog
        memory
        text
      ];
      license = lib.licenses.mit;
    };

  protoSource = runCommandLocal "island-proto-src" { } ''
    mkdir -p "$out/gen"
    cp ${../backend/proto/island-proto.cabal} "$out/island-proto.cabal"
    cp -r ${protoHs}/Proto "$out/gen/"
  '';

  protoPackage =
    {
      mkDerivation,
      base,
      proto-lens-runtime,
    }:
    mkDerivation {
      pname = "island-proto";
      version = "0.1.0.0";
      src = protoSource;
      doHaddock = false;
      enableLibraryProfiling = false;
      enableSharedLibraries = false;
      libraryHaskellDepends = [
        base
        proto-lens-runtime
      ];
      license = lib.licenses.mit;
    };

  serverSource = toSource {
    root = ../backend/server;
    fileset = unions [
      ../backend/server/island-server.cabal
      ../backend/server/src
      ../backend/server/app
      ../backend/server/cbits
      ../backend/server/test
    ];
  };

  serverPackage =
    {
      mkDerivation,
      aeson,
      async,
      base,
      base16-bytestring,
      base64-bytestring,
      beam-core,
      beam-sqlite,
      bytestring,
      containers,
      crypton,
      crypton-x509,
      directory,
      entropy,
      extra,
      filepath,
      hedgehog,
      http-client,
      http-client-tls,
      http-types,
      island-core,
      island-proto,
      lens-family,
      memory,
      network,
      optparse-applicative,
      peculiar-rpc,
      process,
      proto-lens,
      qrcode-core,
      sqlite-simple,
      stm,
      temporary,
      text,
      time,
      tls,
      unix,
    }:
    mkDerivation {
      pname = "island-server";
      version = "0.1.0.0";
      src = serverSource;
      doHaddock = false;
      enableLibraryProfiling = false;
      enableSharedLibraries = false;
      isLibrary = true;
      isExecutable = true;
      libraryHaskellDepends = [
        aeson
        async
        base
        base16-bytestring
        base64-bytestring
        beam-core
        beam-sqlite
        bytestring
        containers
        crypton
        crypton-x509
        directory
        entropy
        extra
        filepath
        http-client
        http-client-tls
        http-types
        island-core
        island-proto
        lens-family
        memory
        network
        optparse-applicative
        peculiar-rpc
        process
        proto-lens
        qrcode-core
        sqlite-simple
        stm
        temporary
        text
        time
        tls
        unix
      ];
      libraryPkgconfigDepends = [ openssl ];
      executableHaskellDepends = [ base ];
      testHaskellDepends = [
        base
        base16-bytestring
        base64-bytestring
        bytestring
        containers
        filepath
        hedgehog
        island-core
        island-proto
        lens-family
        peculiar-rpc
        proto-lens
        temporary
        text
      ];
      license = lib.licenses.mit;
      mainProgram = "island";
    };

  core = haskellPackages.callPackage corePackage { };
  proto = haskellPackages.callPackage protoPackage { };
in
{
  inherit core proto;
  server = haskellPackages.callPackage serverPackage {
    island-core = core;
    island-proto = proto;
    peculiar-rpc = rpc;
  };
}
