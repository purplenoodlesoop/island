import "dart:convert";
import "dart:typed_data";

import "package:fast_immutable_collections/fast_immutable_collections.dart";

typedef WebStatus = ({int code, String message});

extension WebFrames on List<int> {
  static Uint8List framed(List<int> message) {
    final header = ByteData(5)..setUint32(1, message.length);
    return Uint8List.fromList([...header.buffer.asUint8List(), ...message]);
  }

  WebStatus? get status => _frames(0).fold<WebStatus?>(
    null,
    (found, frame) => frame.trailer ? _statusOf(frame.body) : found,
  );

  IList<({bool trailer, List<int> body})> _frames(int at) {
    if (at + 5 > length) {
      return const IListConst([]);
    }
    final size = ByteData.sublistView(
      Uint8List.fromList(sublist(at + 1, at + 5)),
    ).getUint32(0);
    final end = at + 5 + size;
    if (end > length) {
      return const IListConst([]);
    }
    return _frames(end)
        .insert(0, (trailer: this[at] & 0x80 != 0, body: sublist(at + 5, end)));
  }

  static WebStatus? _statusOf(List<int> body) {
    final fields = {
      for (final line in latin1.decode(body).split("\r\n"))
        if (line.indexOf(":") case final int at when at > 0)
          line.substring(0, at).trim().toLowerCase(): line
              .substring(at + 1)
              .trim(),
    };
    return switch (int.tryParse(fields["grpc-status"] ?? "")) {
      final int code => (
        code: code,
        message: Uri.decodeComponent(fields["grpc-message"] ?? ""),
      ),
      null => null,
    };
  }
}
