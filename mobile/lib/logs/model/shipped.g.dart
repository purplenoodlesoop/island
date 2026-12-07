// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'shipped.dart';

// **************************************************************************
// JsonSerializableGenerator
// **************************************************************************

_Shipped _$ShippedFromJson(Map<String, dynamic> json) => _Shipped(
  at: DateTime.parse(json['at'] as String),
  there: json['there'] == null
      ? const ISetConst({})
      : ISet<String>.fromJson(json['there'], (value) => value as String),
);

Map<String, dynamic> _$ShippedToJson(_Shipped instance) => <String, dynamic>{
  'at': instance.at.toIso8601String(),
  'there': instance.there.toJson((value) => value),
};
