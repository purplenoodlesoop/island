import "dart:io";

import "package:island/island/edge.dart";
import "package:island/island/model/deployment.dart";
import "package:island/ssh/model/ssh_layout.dart";

final class SshAccess {
  const SshAccess(this.layout, {this.keygen = "/usr/bin/ssh-keygen"});

  final SshLayout layout;
  final String keygen;

  /// What was done, and when the certificate is to be renewed.
  Future<({List<String> lines, DateTime? renewAt})> keep(
    Deployment at,
    DateTime now,
  ) async {
    await Directory(layout.directory).create(recursive: true);
    final made = await _keyed();
    final listed = await Edge.revoked(at);
    final hosts = listed.hosts.where(layout.safeHost).toList();
    await _write(layout.revoked, listed.krl);
    await _write(
      layout.knownHosts,
      layout.knownHostsLine(hosts, listed.authority).codeUnits,
    );
    final renewed = made || await _due(now) ? await _renew(at) : null;
    await _write(layout.config, layout.clientConfig(hosts).codeUnits);
    return (lines: [?renewed, ?await _include()], renewAt: await _renewAt());
  }

  Future<bool> _keyed() async {
    if (File(layout.key).existsSync()) {
      return false;
    }
    final made = await Process.run(keygen, [
      "-q",
      "-t",
      "ed25519",
      "-N",
      "",
      "-C",
      "island",
      "-f",
      layout.key,
    ]);
    if (made.exitCode != 0) {
      throw StateError("ssh-keygen could not make a key: ${made.stderr}");
    }
    return true;
  }

  Future<bool> _due(DateTime now) async {
    final at = await _renewAt();
    if (!File(layout.certificate).existsSync() ||
        at == null ||
        !now.isBefore(at)) {
      return true;
    }
    final checked = await Process.run(keygen, [
      "-Q",
      "-f",
      layout.revoked,
      layout.certificate,
    ]);
    return checked.exitCode != 0;
  }

  Future<DateTime?> _renewAt() async {
    final after = File(layout.renewAfter);
    if (!after.existsSync()) {
      return null;
    }
    final seconds = int.tryParse((await after.readAsString()).trim());
    return seconds == null
        ? null
        : DateTime.fromMillisecondsSinceEpoch(seconds * 1000);
  }

  Future<String> _renew(Deployment at) async {
    final public = (await File(layout.publicKey).readAsString()).trim();
    final answer = await Edge.certify(at, public);
    if (!answer.certificate.startsWith("ssh-ed25519-cert-v01@openssh.com ")) {
      throw StateError("the hub's answer is not an ed25519 certificate");
    }
    final after = answer.validAfter.toInt();
    final before = answer.validBefore.toInt();
    await _write(layout.certificate, "${answer.certificate}\n".codeUnits);
    await _write(
      layout.renewAfter,
      "${after + (before - after) ~/ 2}\n".codeUnits,
    );
    final until = DateTime.fromMillisecondsSinceEpoch(before * 1000);
    return "SSH certificate renewed until $until";
  }

  Future<String?> _include() async {
    final file = File(layout.userConfig);
    final existing = file.existsSync() ? await file.readAsString() : "";
    final wanted = layout.included(existing);
    if (wanted == existing) {
      return null;
    }
    if (FileSystemEntity.isLinkSync(layout.userConfig)) {
      return "~/.ssh/config is managed elsewhere: "
          "put `${SshLayout.include}` at its top";
    }
    await _write(layout.userConfig, wanted.codeUnits);
    return "added `${SshLayout.include}` to ~/.ssh/config";
  }

  Future<void> _write(String path, List<int> bytes) async {
    final file = File(path);
    if (file.existsSync() && _same(await file.readAsBytes(), bytes)) {
      return;
    }
    final staging = File("$path.new");
    await staging.writeAsBytes(bytes, flush: true);
    await staging.rename(path);
  }

  bool _same(List<int> one, List<int> other) =>
      one.length == other.length &&
      Iterable<int>.generate(one.length)
          .every((index) => one[index] == other[index]);
}
