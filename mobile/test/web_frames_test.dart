import "dart:convert";

import "package:flutter_test/flutter_test.dart";
import "package:island/logs/model/web_frames.dart";

void main() {
  test("a message is framed with its length", () {
    expect(WebFrames.framed([7, 8, 9]), [0, 0, 0, 0, 3, 7, 8, 9]);
  });

  test("the status comes from the trailer frame", () {
    final trailer = latin1.encode(
      "grpc-status: 7\r\ngrpc-message: not%20a%20member\r\n",
    );
    final answer = [
      ...WebFrames.framed([1, 2]),
      0x80,
      0,
      0,
      0,
      trailer.length,
      ...trailer,
    ];
    expect(answer.status, (code: 7, message: "not a member"));
  });

  test("an answer without a trailer has no status", () {
    expect(WebFrames.framed([1]).status, isNull);
    expect(const <int>[0, 0].status, isNull);
  });
}
