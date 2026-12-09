final class SshLayout {
  const SshLayout(this.home);

  factory SshLayout.of(String home) =>
      SshLayout(home.split("/Library/Containers/").first);

  final String home;

  static const include = "Include ~/.ssh/island/config";

  String get directory => "$home/.ssh/island";

  String get key => "$directory/id_ed25519";

  String get publicKey => "$key.pub";

  String get certificate => "$key-cert.pub";

  String get knownHosts => "$directory/known_hosts";

  String get revoked => "$directory/revoked.krl";

  String get config => "$directory/config";

  String get renewAfter => "$directory/renew-after";

  String get userConfig => "$home/.ssh/config";

  String clientConfig(Iterable<String> hosts) => hosts.isEmpty
      ? ""
      : [
          "Match host ${hosts.join(",")}",
          "  IdentityFile ~/.ssh/island/id_ed25519",
          "  CertificateFile ~/.ssh/island/id_ed25519-cert.pub",
          "  UserKnownHostsFile ~/.ssh/known_hosts ~/.ssh/island/known_hosts",
          "  RevokedHostKeys ~/.ssh/island/revoked.krl",
          for (final (names, address) in machines(hosts)) ...[
            "Host ${names.join(" ")}",
            "  HostName $address",
          ],
          "Match all",
          "",
        ].join("\n");

  /// The hub lists each machine as its names, then its island address: every
  /// name before an address belongs to it, and names after the last none.
  List<(List<String>, String)> machines(Iterable<String> hosts) => hosts.fold(
    (pending: const <String>[], done: const <(List<String>, String)>[]),
    (acc, host) => isAddress(host)
        ? (
            pending: const <String>[],
            done: acc.pending.isEmpty
                ? acc.done
                : [...acc.done, (acc.pending, host)],
          )
        : (pending: [...acc.pending, host], done: acc.done),
  ).done;

  bool isAddress(String host) =>
      host.contains(":") || RegExp(r"^[0-9]+(\.[0-9]+){3}$").hasMatch(host);

  String knownHostsLine(Iterable<String> hosts, String authority) =>
      hosts.isEmpty ? "" : "@cert-authority ${hosts.join(",")} $authority\n";

  String included(String existing) =>
      existing.split("\n").map((line) => line.trim()).contains(include)
      ? existing
      : "$include\n\n$existing";

  bool safeHost(String host) => RegExp(r"^[A-Za-z0-9.:-]+$").hasMatch(host);
}
