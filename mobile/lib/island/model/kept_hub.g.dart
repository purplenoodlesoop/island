// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'kept_hub.dart';

// **************************************************************************
// JsonSerializableGenerator
// **************************************************************************

_KeptHub _$KeptHubFromJson(Map<String, dynamic> json) => _KeptHub(
  listedAt: DateTime.parse(json['listedAt'] as String),
  candidates: json['candidates'] == null
      ? const IListConst<String>([])
      : IList<String>.fromJson(json['candidates'], (value) => value as String),
);

Map<String, dynamic> _$KeptHubToJson(_KeptHub instance) => <String, dynamic>{
  'listedAt': instance.listedAt.toIso8601String(),
  'candidates': instance.candidates.toJson((value) => value),
};
