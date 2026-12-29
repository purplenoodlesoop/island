import "dart:async";
import "dart:convert";
import "dart:io";
import "dart:typed_data";

import "package:flutter_test/flutter_test.dart";
import "package:island_tunnel/island_tunnel.dart";

List<int> _framed(Object? message) {
  final body = utf8.encode(jsonEncode(message));
  return [
    ...(ByteData(4)..setUint32(0, body.length)).buffer.asUint8List(),
    ...body,
  ];
}

/// A stand-in for `island tunneld` on a Unix socket: it reads one framed
/// call, then answers with `answer`, each element one frame (or raw bytes).
final class _Helper {
  _Helper._(this.path);

  final String path;
  final calls = <Map<String, Object?>>[];
  final closed = Completer<void>();
  Socket? connection;

  static Future<_Helper> serving(
    List<Object?> answer, {
    bool hangUp = false,
  }) async {
    final directory = await Directory.systemTemp.createTemp("island-helper");
    final path = "${directory.path}/tunnel.sock";
    final server = await ServerSocket.bind(
      InternetAddress(path, type: InternetAddressType.unix),
      0,
    );
    final helper = _Helper._(path);
    addTearDown(() async {
      await server.close();
      await directory.delete(recursive: true);
    });
    server.listen((socket) {
      helper.connection = socket;
      final received = <int>[];
      var answered = false;
      socket.listen(
        (chunk) {
          received.addAll(chunk);
          if (answered || received.length < 4) {
            return;
          }
          final size = ByteData.sublistView(
            Uint8List.fromList(received),
            0,
            4,
          ).getUint32(0);
          if (received.length < 4 + size) {
            return;
          }
          answered = true;
          helper.calls.add(
            jsonDecode(utf8.decode(received.sublist(4, 4 + size)))
                as Map<String, Object?>,
          );
          for (final frame in answer) {
            socket.add(frame is List<int> ? frame : _framed(frame));
          }
          if (hangUp) {
            unawaited(socket.close());
          }
        },
        onDone: () {
          if (!helper.closed.isCompleted) {
            helper.closed.complete();
          }
        },
      );
    });
    return helper;
  }
}

void main() {
  const watching = {"reply": "watching"};
  const replay = [
    watching,
    {"event": "state", "state": "connected"},
    {"event": "link", "key": "home=", "handshake": 1796733575},
    {"event": "link", "key": "edge=", "handshake": 0},
  ];

  test(
    "the helper's link line, in Unix seconds, arrives in milliseconds",
    () async {
      // Exactly what island tunneld's encoder writes (#513,
      // backend/Island/Desktop/MessageTest.kelp: News.Link(handshake = 1796733575, …)).
      const line =
          '{"event":"link","handshake":1796733575,'
          '"key":"wRs65914Nvipn5KxpZYnwm7AI+kAjaWhUV55Ey5FQ1g="}';
      final helper = await _Helper.serving([
        watching,
        utf8.encode(line).framed,
      ], hangUp: true);
      expect(await IslandTunnelLinux(socket: helper.path).events().toList(), [
        const LinkChanged(
          "wRs65914Nvipn5KxpZYnwm7AI+kAjaWhUV55Ey5FQ1g=",
          1796733575000,
        ),
      ]);
    },
  );

  group("events", () {
    test("skip the reply and yield the replayed state and links, handshakes "
        "in milliseconds", () async {
      final helper = await _Helper.serving([...replay], hangUp: true);
      final events = await IslandTunnelLinux(socket: helper.path)
          .events()
          .toList();
      expect(helper.calls, [
        {"call": "watch"},
      ]);
      expect(events, const [
        TunnelStateChanged(TunnelState.connected),
        LinkChanged("home=", 1796733575000),
        LinkChanged("edge=", 0),
      ]);
    });

    test("frames split across reads and joined in one read are each one "
        "event", () async {
      final bytes = [for (final frame in replay) ..._framed(frame)];
      final helper = await _Helper.serving([
        bytes.sublist(0, 3),
        bytes.sublist(3, 40),
        bytes.sublist(40),
      ], hangUp: true);
      expect(
        await IslandTunnelLinux(socket: helper.path).events().toList(),
        hasLength(3),
      );
    });

    test("an unknown frame is skipped", () async {
      final helper = await _Helper.serving([
        watching,
        {"event": "sideways"},
        "not an event",
        {"event": "wake"},
      ], hangUp: true);
      expect(
        await IslandTunnelLinux(socket: helper.path).events().toList(),
        const [DeviceWoke()],
      );
    });

    test("end when the helper closes the connection", () async {
      final helper = await _Helper.serving([watching], hangUp: true);
      final done = Completer<void>();
      IslandTunnelLinux(socket: helper.path)
          .events()
          .listen(null, onDone: done.complete);
      await done.future.timeout(const Duration(seconds: 5));
    });

    test("end at once with no helper", () async {
      final directory = await Directory.systemTemp.createTemp("island-none");
      addTearDown(() => directory.delete(recursive: true));
      expect(
        await IslandTunnelLinux(socket: "${directory.path}/tunnel.sock")
            .events()
            .toList(),
        isEmpty,
      );
    });

    test("end at once against an older helper", () async {
      final helper = await _Helper.serving([
        {"reply": "error", "message": "no such call: watch"},
      ]);
      expect(
        await IslandTunnelLinux(socket: helper.path)
            .events()
            .toList()
            .timeout(const Duration(seconds: 5)),
        isEmpty,
      );
    });

    test("close the connection when cancelled", () async {
      final helper = await _Helper.serving([...replay]);
      final first = Completer<void>();
      final subscription = IslandTunnelLinux(socket: helper.path)
          .events()
          .listen((_) {
            if (!first.isCompleted) {
              first.complete();
            }
          });
      await first.future.timeout(const Duration(seconds: 5));
      await subscription.cancel();
      await helper.closed.future.timeout(const Duration(seconds: 5));
    });
  });
}

extension on List<int> {
  List<int> get framed => [
    ...(ByteData(4)..setUint32(0, length)).buffer.asUint8List(),
    ...this,
  ];
}
