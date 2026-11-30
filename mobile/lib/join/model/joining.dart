import "package:freezed_annotation/freezed_annotation.dart";
import "package:island/app/name.dart";
import "package:island/join/model/invitation.dart";

part "joining.freezed.dart";

@freezed
abstract class JoinForm with _$JoinForm {
  const factory JoinForm({
    required Invitation invitation,
    required String name,
  }) = _JoinForm;
}

final class JoinRefused implements Exception {
  const JoinRefused(this.problem);

  final String problem;

  static const unknown =
      "This device doesn't know your island yet. Scan the code or paste the "
      "invite instead.";

  static const older =
      "This code comes from an older $appName app. Update the app that made "
      "it and make a new code.";

  static const another =
      "This invite is for another island than the one this app was built for.";

  static const mismatch =
      "The island that answered isn't the one this invite names. Make a new "
      "code and try again.";

  static const unreadable =
      "That isn't an island invite. Copy it again from the device that made "
      "it.";
}

@freezed
sealed class Joining with _$Joining {
  const factory Joining.idle() = JoiningIdle;

  const factory Joining.working() = JoiningWorking;

  const factory Joining.failed(String problem, {String? detail}) =
      JoiningFailed;
}
