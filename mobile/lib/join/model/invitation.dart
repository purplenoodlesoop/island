import "package:freezed_annotation/freezed_annotation.dart";
import "package:island/gen/island/v1/island.pb.dart";
import "package:island/island/model/deployment.dart";
import "package:island/island/model/network.dart";

part "invitation.freezed.dart";

@freezed
abstract class NetworkPointer with _$NetworkPointer {
  const factory NetworkPointer({
    required String host,
    required int port,
    required String digest,
  }) = _NetworkPointer;

  const NetworkPointer._();

  String get endpoint => host.contains(":") ? "[$host]:$port" : "$host:$port";

  static NetworkPointer? parsed(String? endpoint, String? digest) {
    if (endpoint == null || digest == null || !_digestShape.hasMatch(digest)) {
      return null;
    }
    final bracketed = RegExp(r"^\[([^\]]+)\]:(\d+)$").firstMatch(endpoint);
    final plain = RegExp(r"^([^\[\]]+):(\d+)$").firstMatch(endpoint);
    final match = bracketed ?? plain;
    final port = int.tryParse(match?.group(2) ?? "");
    return match == null || port == null || port <= 0 || port > 65535
        ? null
        : NetworkPointer(host: match.group(1)!, port: port, digest: digest);
  }

  static final _digestShape = RegExp(r"^[A-Za-z0-9_-]{43}$");
}

@freezed
sealed class Invitation with _$Invitation {
  const factory Invitation.code(String code, {NetworkPointer? network}) =
      InvitationCode;

  const factory Invitation.pin(String pin) = InvitationPin;

  const Invitation._();

  static const scheme = "island";

  static Invitation? scanned(String text) {
    final uri = Uri.tryParse(text.trim());
    final query = uri?.queryParameters ?? const <String, String>{};
    final code = query["code"];
    if (uri == null ||
        uri.scheme != scheme ||
        uri.path != "enrol" ||
        code == null ||
        code.isEmpty) {
      return null;
    }
    if (!query.containsKey("edge") && !query.containsKey("network")) {
      return Invitation.code(code);
    }
    final network = NetworkPointer.parsed(query["edge"], query["network"]);
    return network == null ? null : Invitation.code(code, network: network);
  }

  static Invitation? typed(String text) {
    final pin = text.trim();
    return RegExp(r"^\d{4}$").hasMatch(pin) ? Invitation.pin(pin) : null;
  }

  static String payload(String code, {Deployment? at}) => Uri(
    scheme: scheme,
    path: "enrol",
    queryParameters: {
      "code": code,
      if (at != null) ...{
        "edge": NetworkPointer(
          host: at.host,
          port: at.port,
          digest: "",
        ).endpoint,
        "network": at.digest,
      },
    },
  ).toString();

  EnrolSecrets request({required String name, required String publicKey}) {
    final request = EnrolSecrets(name: name, publicKey: publicKey);
    switch (this) {
      case InvitationCode(:final code):
        request.invitation = .code(code);
      case InvitationPin(:final pin):
        request.invitation = .pin(pin);
    }
    return request;
  }
}
