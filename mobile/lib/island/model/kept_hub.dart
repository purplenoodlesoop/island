import "package:fast_immutable_collections/fast_immutable_collections.dart";
import "package:freezed_annotation/freezed_annotation.dart";

part "kept_hub.freezed.dart";
part "kept_hub.g.dart";

@freezed
abstract class KeptHub with _$KeptHub {
  const factory KeptHub({
    required DateTime listedAt,
    @Default(IListConst<String>([])) IList<String> candidates,
  }) = _KeptHub;

  factory KeptHub.fromJson(Map<String, Object?> json) =>
      _$KeptHubFromJson(json);
}
