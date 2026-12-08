{
  lib,
  haskellPackages,
  openssl,
  rpc,
  protoHs,
  runCommandLocal,
}:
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
      aeson,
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
      time,
      transformers,
    }:
    mkDerivation {
      pname = "island-core";
      version = "0.1.0.0";
      src = coreSource;
      doHaddock = false;
      enableLibraryProfiling = false;
      libraryHaskellDepends = [
        aeson
        base
        base16-bytestring
        base64-bytestring
        bytestring
        containers
        crypton
        extra
        memory
        text
        time
        transformers
      ];
      testHaskellDepends = [
        base
        base16-bytestring
        base64-bytestring
        bytestring
        containers
        crypton
        extra
        hedgehog
        memory
        text
        time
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
      hinotify ? null,
      stdenv,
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
      ]
      # inotify is Linux's: the agent, which watches the drain's key files with it, runs only there.
      ++ lib.optional stdenv.hostPlatform.isLinux hinotify;
      libraryPkgconfigDepends = [ openssl ];
      executableHaskellDepends = [ base ];
      testHaskellDepends = [
        base
        base16-bytestring
        base64-bytestring
        bytestring
        containers
        crypton
        filepath
        hedgehog
        island-core
        island-proto
        lens-family
        memory
        peculiar-rpc
        proto-lens
        temporary
        text
        time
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
