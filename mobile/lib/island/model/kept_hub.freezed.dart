// GENERATED CODE - DO NOT MODIFY BY HAND
// coverage:ignore-file
// ignore_for_file: type=lint, type=warning, deprecated_member_use, deprecated_member_use_from_same_package
// ignore_for_file: unused_element, deprecated_member_use, deprecated_member_use_from_same_package, use_function_type_syntax_for_parameters, unnecessary_const, avoid_init_to_null, invalid_override_different_default_values_named, prefer_expression_function_bodies, annotate_overrides, invalid_annotation_target, unnecessary_question_mark

part of 'kept_hub.dart';

// **************************************************************************
// FreezedGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// dart format off
T _$identity<T>(T value) => value;

/// @nodoc
mixin _$KeptHub {

 DateTime get listedAt; IList<String> get candidates;
/// Create a copy of KeptHub
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$KeptHubCopyWith<KeptHub> get copyWith => _$KeptHubCopyWithImpl<KeptHub>(this as KeptHub, _$identity);

  /// Serializes this KeptHub to a JSON map.
  Map<String, dynamic> toJson();


@override
bool operator ==(Object other) {
  final _this = this as KeptHub;
  return identical(this, other) || (other.runtimeType == runtimeType&&other is KeptHub&&(identical(other.listedAt, _this.listedAt) || other.listedAt == _this.listedAt)&&const DeepCollectionEquality().equals(other.candidates, _this.candidates));
}

@JsonKey(includeFromJson: false, includeToJson: false)
@override
int get hashCode {
  final _this = this as KeptHub;
  return Object.hash(runtimeType,_this.listedAt,const DeepCollectionEquality().hash(_this.candidates));
}

@override
String toString() {
  final _this = this as KeptHub;
  return 'KeptHub(listedAt: ${_this.listedAt}, candidates: ${_this.candidates})';
}


}

/// @nodoc
abstract mixin class $KeptHubCopyWith<$Res>  {
  factory $KeptHubCopyWith(KeptHub value, $Res Function(KeptHub) _then) = _$KeptHubCopyWithImpl;
@useResult
$Res call({
 DateTime listedAt, IList<String> candidates
});




}
/// @nodoc
class _$KeptHubCopyWithImpl<$Res>
    implements $KeptHubCopyWith<$Res> {
  _$KeptHubCopyWithImpl(this._self, this._then);

  final KeptHub _self;
  final $Res Function(KeptHub) _then;

/// Create a copy of KeptHub
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') @override $Res call({Object? listedAt = null,Object? candidates = null,}) {
  return _then(KeptHub(
listedAt: null == listedAt ? _self.listedAt : listedAt // ignore: cast_nullable_to_non_nullable
as DateTime,candidates: null == candidates ? _self.candidates : candidates // ignore: cast_nullable_to_non_nullable
as IList<String>,
  ));
}

}


/// Adds pattern-matching-related methods to [KeptHub].
extension KeptHubPatterns on KeptHub {
/// A variant of `map` that fallback to returning `orElse`.
///
/// It is equivalent to doing:
/// ```dart
/// switch (sealedClass) {
///   case final Subclass value:
///     return ...;
///   case _:
///     return orElse();
/// }
/// ```

@optionalTypeArgs TResult maybeMap<TResult extends Object?>(TResult Function( _KeptHub value)?  $default,{required TResult orElse(),}){
final _that = this;
switch (_that) {
case _KeptHub() when $default != null:
return $default(_that);case _:
  return orElse();

}
}
/// A `switch`-like method, using callbacks.
///
/// Callbacks receives the raw object, upcasted.
/// It is equivalent to doing:
/// ```dart
/// switch (sealedClass) {
///   case final Subclass value:
///     return ...;
///   case final Subclass2 value:
///     return ...;
/// }
/// ```

@optionalTypeArgs TResult map<TResult extends Object?>(TResult Function( _KeptHub value)  $default,){
final _that = this;
switch (_that) {
case _KeptHub():
return $default(_that);case _:
  throw StateError('Unexpected subclass');

}
}
/// A variant of `map` that fallback to returning `null`.
///
/// It is equivalent to doing:
/// ```dart
/// switch (sealedClass) {
///   case final Subclass value:
///     return ...;
///   case _:
///     return null;
/// }
/// ```

@optionalTypeArgs TResult? mapOrNull<TResult extends Object?>(TResult? Function( _KeptHub value)?  $default,){
final _that = this;
switch (_that) {
case _KeptHub() when $default != null:
return $default(_that);case _:
  return null;

}
}
/// A variant of `when` that fallback to an `orElse` callback.
///
/// It is equivalent to doing:
/// ```dart
/// switch (sealedClass) {
///   case Subclass(:final field):
///     return ...;
///   case _:
///     return orElse();
/// }
/// ```

@optionalTypeArgs TResult maybeWhen<TResult extends Object?>(TResult Function( DateTime listedAt,  IList<String> candidates)?  $default,{required TResult orElse(),}) {final _that = this;
switch (_that) {
case _KeptHub() when $default != null:
return $default(_that.listedAt,_that.candidates);case _:
  return orElse();

}
}
/// A `switch`-like method, using callbacks.
///
/// As opposed to `map`, this offers destructuring.
/// It is equivalent to doing:
/// ```dart
/// switch (sealedClass) {
///   case Subclass(:final field):
///     return ...;
///   case Subclass2(:final field2):
///     return ...;
/// }
/// ```

@optionalTypeArgs TResult when<TResult extends Object?>(TResult Function( DateTime listedAt,  IList<String> candidates)  $default,) {final _that = this;
switch (_that) {
case _KeptHub():
return $default(_that.listedAt,_that.candidates);case _:
  throw StateError('Unexpected subclass');

}
}
/// A variant of `when` that fallback to returning `null`
///
/// It is equivalent to doing:
/// ```dart
/// switch (sealedClass) {
///   case Subclass(:final field):
///     return ...;
///   case _:
///     return null;
/// }
/// ```

@optionalTypeArgs TResult? whenOrNull<TResult extends Object?>(TResult? Function( DateTime listedAt,  IList<String> candidates)?  $default,) {final _that = this;
switch (_that) {
case _KeptHub() when $default != null:
return $default(_that.listedAt,_that.candidates);case _:
  return null;

}
}

}

/// @nodoc
@JsonSerializable()

class _KeptHub implements KeptHub {
  const _KeptHub({required this.listedAt, this.candidates = const IListConst<String>([])});
  factory _KeptHub.fromJson(Map<String, dynamic> json) => _$KeptHubFromJson(json);

@override final  DateTime listedAt;
@override@JsonKey() final  IList<String> candidates;

/// Create a copy of KeptHub
/// with the given fields replaced by the non-null parameter values.
@override @JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
_$KeptHubCopyWith<_KeptHub> get copyWith => __$KeptHubCopyWithImpl<_KeptHub>(this, _$identity);

@override
Map<String, dynamic> toJson() {
  return _$KeptHubToJson(this, );
}

@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is _KeptHub&&(identical(other.listedAt, listedAt) || other.listedAt == listedAt)&&const DeepCollectionEquality().equals(other.candidates, candidates));
}

@JsonKey(includeFromJson: false, includeToJson: false)
@override
int get hashCode {
    return Object.hash(runtimeType,listedAt,const DeepCollectionEquality().hash(candidates));
}

@override
String toString() {
    return 'KeptHub(listedAt: $listedAt, candidates: $candidates)';
}


}

/// @nodoc
abstract mixin class _$KeptHubCopyWith<$Res> implements $KeptHubCopyWith<$Res> {
  factory _$KeptHubCopyWith(_KeptHub value, $Res Function(_KeptHub) _then) = __$KeptHubCopyWithImpl;
@override @useResult
$Res call({
 DateTime listedAt, IList<String> candidates
});




}
/// @nodoc
class __$KeptHubCopyWithImpl<$Res>
    implements _$KeptHubCopyWith<$Res> {
  __$KeptHubCopyWithImpl(this._self, this._then);

  final _KeptHub _self;
  final $Res Function(_KeptHub) _then;

/// Create a copy of KeptHub
/// with the given fields replaced by the non-null parameter values.
@override @pragma('vm:prefer-inline') $Res call({Object? listedAt = null,Object? candidates = null,}) {
  return _then(_KeptHub(
listedAt: null == listedAt ? _self.listedAt : listedAt // ignore: cast_nullable_to_non_nullable
as DateTime,candidates: null == candidates ? _self.candidates : candidates // ignore: cast_nullable_to_non_nullable
as IList<String>,
  ));
}


}

// dart format on
