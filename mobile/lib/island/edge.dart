import "dart:convert";
import "dart:io";

import "package:crypto/crypto.dart";
import "package:fixnum/fixnum.dart";
import "package:flutter/services.dart";
import "package:grpc/grpc.dart";
import "package:grpc/grpc_connection_interface.dart" show ClientChannelBase;
import "package:island/gen/island/v1/island.pbgrpc.dart";
import "package:island/island/keeper.dart";
import "package:island/island/model/deployment.dart";
import "package:island/island/model/keys.dart";
import "package:island/island/model/ladder.dart";
import "package:island/island/model/network.dart";
import "package:island/join/model/invitation.dart";
import "package:island/join/model/joining.dart";
import "package:island_tunnel/island_tunnel.dart";

class Edge {
  const Edge({this.keeper = const Keeper(), this.baked = bakedAsset});

  final Keeper keeper;
  final Future<String?> Function() baked;

  static const asset = "assets/deployment.json";

  static Future<String?> bakedAsset() async {
    try {
      return await rootBundle.loadString(asset);
    } on Object {
      return null;
    }
  }

  Future<Deployment?> bakedDeployment() async {
    final text = await baked();
    return text == null || text.trim().isEmpty
        ? null
        : Deployment.fromJson(jsonDecode(text) as Map<String, Object?>);
  }

  Future<Deployment?> deployment() async {
    final stored = await keeper.network();
    if (stored != null) {
      if (DeploymentNetwork.decoded(stored) case final Deployment held) {
        return held;
      }
    }
    final pinned = await bakedDeployment();
    if (pinned != null) {
      await keeper.keepNetwork(pinned.encoded);
    }
    return pinned;
  }

  Future<Deployment?> bakedOffer() async {
    final pinned = await bakedDeployment();
    final held = await deployment();
    return pinned == null || held == null || pinned.sameContent(held)
        ? null
        : pinned.following(held);
  }

  Future<({Deployment at, Uint8List? fetched})> target(
    Invitation invitation,
  ) async {
    final known = await deployment();
    final (code, pointer) = switch (invitation) {
      InvitationCode(:final code, :final network) => (code, network),
      InvitationPin() => (null, null),
    };
    if (pointer == null || code == null || known?.digest == pointer.digest) {
      return known == null
          ? throw JoinRefused(
              code == null ? JoinRefused.unknown : JoinRefused.older,
            )
          : (at: known, fetched: null);
    }
    if (await bakedDeployment() != null) {
      throw const JoinRefused(JoinRefused.another);
    }
    final fetched = await network(pointer, code);
    final at = NetworkBytes.digestText(fetched) == pointer.digest
        ? DeploymentNetwork.decoded(fetched)
        : null;
    return at == null
        ? throw const JoinRefused(JoinRefused.mismatch)
        : (at: at, fetched: fetched);
  }

  Future<Uint8List> network(NetworkPointer pointer, String code) async {
    final named = base64Url.decode(base64Url.normalize(pointer.digest));
    final channel = ClientChannel(
      pointer.host,
      port: pointer.port,
      options: ChannelOptions(
        credentials: ChannelCredentials.secure(
          onBadCertificate: (_, _) => true,
        ),
        connectTimeout: const Duration(seconds: 10),
      ),
    );
    try {
      final reply = await EnrolmentClient(channel).network(
        NetworkRequest(token: requestToken(code), digest: named),
        options: CallOptions(timeout: const Duration(seconds: 20)),
      );
      return Uint8List.fromList(reply.network);
    } finally {
      await channel.shutdown();
    }
  }

  Future<Membership> enrol(
    IslandTunnel tunnel,
    EnrolSecrets secrets,
    Deployment at,
  ) async {
    final sealing = await tunnel.kemEncapsulate(base64Decode(at.edgeKem));
    final channel = pinned(at, at.host, at.port);
    try {
      final reply = await EnrolmentClient(channel).enrol(
        EnrolRequest(
          edgeKemCiphertext: sealing.ciphertext,
          sealed: sealing.secret.sealed(
            "island/v1 enrol request",
            secrets.writeToBuffer(),
          ),
        ),
        options: CallOptions(timeout: const Duration(seconds: 20)),
      );
      final opened = sealing.secret.opened(
        "island/v1 enrol reply",
        reply.sealed,
      );
      if (opened == null) {
        throw const FormatException("the edge's reply did not open");
      }
      return Membership.fromBuffer(opened);
    } finally {
      await channel.shutdown();
    }
  }

  static Future<T> calling<T>(
    Deployment at,
    String base,
    Future<T> Function(IslandClient client) call, {
    Duration timeout = const Duration(seconds: 15),
  }) async {
    final channel = island(at);
    try {
      return await call(client(channel, base, CallOptions(timeout: timeout)));
    } finally {
      await channel.shutdown();
    }
  }

  static Future<SignedRoster?> current(Deployment at) async {
    final channel = _hub(at);
    try {
      final held = await HubClient(channel).current(
        CurrentRequest(),
        options: CallOptions(timeout: const Duration(seconds: 15)),
      );
      return held.hasRoster() ? held.roster : null;
    } finally {
      await channel.shutdown();
    }
  }

  static Future<List<SignedRoster>> history(Deployment at, Int64 after) async {
    final channel = _hub(at);
    try {
      return (await HubClient(channel).history(
        HistoryRequest(after: after),
        options: CallOptions(timeout: const Duration(seconds: 15)),
      )).rosters;
    } finally {
      await channel.shutdown();
    }
  }

  static Future<List<SignedRoster>> edgeHistory(
    Deployment at,
    String base,
    Int64 after,
  ) => calling(
    at,
    base,
    (client) async =>
        (await client.history(IslandHistoryRequest(after: after))).rosters,
  );

  static Future<PairResponse> hubPair(Deployment at, PairRequest offer) async {
    final channel = _hub(at);
    try {
      return (await HubClient(channel).pair(
        HubPairRequest(offer: offer),
        options: CallOptions(timeout: const Duration(seconds: 15)),
      )).answer;
    } finally {
      await channel.shutdown();
    }
  }

  static Future<SignedDirectory> hubDirectory(
    Deployment at,
    Iterable<String> candidates,
    String start,
  ) async {
    final channel = _hub(at);
    try {
      return (await HubClient(channel).directory(
        HubDirectoryRequest(
          start: base64Decode(start),
          candidates: [
            for (final candidate in candidates)
              Candidate(
                host: candidate.endpointHost?.address ?? "",
                port: int.tryParse(candidate.split(":").last) ?? 0,
              ),
          ],
        ),
        options: CallOptions(timeout: const Duration(seconds: 15)),
      )).directory;
    } finally {
      await channel.shutdown();
    }
  }

  static Stream<SignedDirectory> watchDirectory(
    Deployment at,
    Iterable<String> candidates,
    String start,
  ) async* {
    final channel = _hub(at);
    try {
      await for (final response in HubClient(channel).watchDirectory(
        WatchDirectoryRequest(
          start: base64Decode(start),
          candidates: [
            for (final candidate in candidates)
              Candidate(
                host: candidate.endpointHost?.address ?? "",
                port: int.tryParse(candidate.split(":").last) ?? 0,
              ),
          ],
        ),
      )) {
        if (response.hasDirectory()) {
          yield response.directory;
        }
      }
    } on GrpcError catch (error) {
      throw error.code == StatusCode.unimplemented
          ? const HubStreamless()
          : error;
    } finally {
      await channel.shutdown();
    }
  }

  /// The second a rejoin is issued at: now, or one past the last one when that
  /// was this same second or later. The edge takes each second once per member
  /// (a replay guard), so two events in one second, as a network change right
  /// after a start, would otherwise have the second rejoin refused.
  static int rejoinIssued(int now, int last) => now > last ? now : last + 1;

  static Future<void> rejoin(
    Deployment at,
    String publicKey,
    String base,
    int issued,
  ) async {
    final channel = pinned(at, at.host, at.port);
    try {
      await EnrolmentClient(channel).rejoin(
        RejoinRequest(
          publicKey: publicKey,
          issuedUnix: Int64(issued),
          proof: base.rejoinProof(publicKey, issued),
        ),
        options: CallOptions(timeout: const Duration(seconds: 10)),
      );
    } finally {
      await channel.shutdown();
    }
  }

  static Future<CertifyResponse> certify(
    Deployment at,
    String publicKey,
  ) async {
    final channel = _hub(at);
    try {
      return await HubClient(channel).certify(
        CertifyRequest(
          publicKey: publicKey,
          kind: CertificateKind.CERTIFICATE_KIND_USER,
        ),
        options: CallOptions(timeout: const Duration(seconds: 15)),
      );
    } finally {
      await channel.shutdown();
    }
  }

  static Future<RevokedResponse> revoked(Deployment at) async {
    final channel = _hub(at);
    try {
      return await HubClient(channel).revoked(
        RevokedRequest(),
        options: CallOptions(timeout: const Duration(seconds: 15)),
      );
    } finally {
      await channel.shutdown();
    }
  }

  static Future<PairResponse> machinePair(
    Deployment at,
    String address,
    PairRequest offer,
  ) async {
    final channel = ClientChannel(
      address,
      port: at.deliverPort,
      options: const ChannelOptions(
        credentials: ChannelCredentials.insecure(),
        connectTimeout: Duration(seconds: 10),
      ),
    );
    try {
      return (await MachineClient(channel).pair(
        MachinePairRequest(offer: offer),
        options: CallOptions(timeout: const Duration(seconds: 15)),
      )).answer;
    } finally {
      await channel.shutdown();
    }
  }

  static ClientChannel _hub(Deployment at) => ClientChannel(
    at.hubAddress,
    port: at.deliverPort,
    options: const ChannelOptions(
      credentials: ChannelCredentials.insecure(),
      connectTimeout: Duration(seconds: 10),
    ),
  );

  static Future<void> deliver(Deployment at, SignedRoster roster) async {
    final channel = ClientChannel(
      at.hubAddress,
      port: at.deliverPort,
      options: const ChannelOptions(
        credentials: ChannelCredentials.insecure(),
        connectTimeout: Duration(seconds: 10),
      ),
    );
    try {
      await HubClient(channel).deliver(
        DeliverRequest(roster: roster),
        options: CallOptions(timeout: const Duration(seconds: 15)),
      );
    } finally {
      await channel.shutdown();
    }
  }

  static IslandClient client(
    ClientChannelBase channel,
    String base, [
    CallOptions? options,
  ]) => IslandClient(
    channel,
    options: options,
    interceptors: [CallTagging(base)],
  );

  static ClientChannel island(Deployment at) =>
      pinned(at, at.edgeAddress, at.coordinatorPort);

  static ClientChannel pinned(Deployment at, String host, int port) {
    final body = at.certificate
        .split("\n")
        .where((line) => !line.startsWith("-----"))
        .join();
    final fingerprint = sha256.convert(base64Decode(body)).toString();
    bool trusted(X509Certificate presented, String _) =>
        sha256.convert(presented.der).toString() == fingerprint;
    return ClientChannel(
      host,
      port: port,
      options: ChannelOptions(
        credentials: ChannelCredentials.secure(
          certificates: utf8.encode(at.certificate),
          onBadCertificate: trusted,
        ),
        connectTimeout: const Duration(seconds: 10),
        keepAlive: const ClientKeepAliveOptions(
          pingInterval: Duration(seconds: 30),
          timeout: Duration(seconds: 10),
          permitWithoutCalls: true,
        ),
      ),
    );
  }
}

final class HubStreamless implements Exception {
  const HubStreamless();

  @override
  String toString() => "home does not offer the directory stream";
}

final class CallTagging extends ClientInterceptor {
  CallTagging(this.base);

  final String base;

  CallOptions _tagged(
    ClientMethod<Object?, Object?> method,
    CallOptions options,
  ) => options.mergedWith(
    CallOptions(
      metadata: {
        "island-call": base.callValue(
          method.path,
          DateTime.now().millisecondsSinceEpoch ~/ 1000,
        ),
      },
    ),
  );

  @override
  ResponseFuture<R> interceptUnary<Q, R>(
    ClientMethod<Q, R> method,
    Q request,
    CallOptions options,
    ClientUnaryInvoker<Q, R> invoker,
  ) => invoker(method, request, _tagged(method, options));

  @override
  ResponseStream<R> interceptStreaming<Q, R>(
    ClientMethod<Q, R> method,
    Stream<Q> requests,
    CallOptions options,
    ClientStreamingInvoker<Q, R> invoker,
  ) => invoker(method, requests, _tagged(method, options));
}
