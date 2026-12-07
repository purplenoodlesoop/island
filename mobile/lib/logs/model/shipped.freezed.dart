// GENERATED CODE - DO NOT MODIFY BY HAND
// coverage:ignore-file
// ignore_for_file: type=lint, type=warning, deprecated_member_use, deprecated_member_use_from_same_package
// ignore_for_file: unused_element, deprecated_member_use, deprecated_member_use_from_same_package, use_function_type_syntax_for_parameters, unnecessary_const, avoid_init_to_null, invalid_override_different_default_values_named, prefer_expression_function_bodies, annotate_overrides, invalid_annotation_target, unnecessary_question_mark

part of 'shipped.dart';

// **************************************************************************
// FreezedGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// dart format off
T _$identity<T>(T value) => value;

/// @nodoc
mixin _$Shipped {

 DateTime get at; ISet<String> get there;
/// Create a copy of Shipped
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$ShippedCopyWith<Shipped> get copyWith => _$ShippedCopyWithImpl<Shipped>(this as Shipped, _$identity);

  /// Serializes this Shipped to a JSON map.
  Map<String, dynamic> toJson();


@override
bool operator ==(Object other) {
  final _this = this as Shipped;
  return identical(this, other) || (other.runtimeType == runtimeType&&other is Shipped&&(identical(other.at, _this.at) || other.at == _this.at)&&const DeepCollectionEquality().equals(other.there, _this.there));
}

@JsonKey(includeFromJson: false, includeToJson: false)
@override
int get hashCode {
  final _this = this as Shipped;
  return Object.hash(runtimeType,_this.at,const DeepCollectionEquality().hash(_this.there));
}

@override
String toString() {
  final _this = this as Shipped;
  return 'Shipped(at: ${_this.at}, there: ${_this.there})';
}


}

/// @nodoc
abstract mixin class $ShippedCopyWith<$Res>  {
  factory $ShippedCopyWith(Shipped value, $Res Function(Shipped) _then) = _$ShippedCopyWithImpl;
@useResult
$Res call({
 DateTime at, ISet<String> there
});




}
/// @nodoc
class _$ShippedCopyWithImpl<$Res>
    implements $ShippedCopyWith<$Res> {
  _$ShippedCopyWithImpl(this._self, this._then);

  final Shipped _self;
  final $Res Function(Shipped) _then;

/// Create a copy of Shipped
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') @override $Res call({Object? at = null,Object? there = null,}) {
  return _then(Shipped(
at: null == at ? _self.at : at // ignore: cast_nullable_to_non_nullable
as DateTime,there: null == there ? _self.there : there // ignore: cast_nullable_to_non_nullable
as ISet<String>,
  ));
}

}


/// Adds pattern-matching-related methods to [Shipped].
extension ShippedPatterns on Shipped {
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

@optionalTypeArgs TResult maybeMap<TResult extends Object?>(TResult Function( _Shipped value)?  $default,{required TResult orElse(),}){
final _that = this;
switch (_that) {
case _Shipped() when $default != null:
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

@optionalTypeArgs TResult map<TResult extends Object?>(TResult Function( _Shipped value)  $default,){
final _that = this;
switch (_that) {
case _Shipped():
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

@optionalTypeArgs TResult? mapOrNull<TResult extends Object?>(TResult? Function( _Shipped value)?  $default,){
final _that = this;
switch (_that) {
case _Shipped() when $default != null:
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

@optionalTypeArgs TResult maybeWhen<TResult extends Object?>(TResult Function( DateTime at,  ISet<String> there)?  $default,{required TResult orElse(),}) {final _that = this;
switch (_that) {
case _Shipped() when $default != null:
return $default(_that.at,_that.there);case _:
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

@optionalTypeArgs TResult when<TResult extends Object?>(TResult Function( DateTime at,  ISet<String> there)  $default,) {final _that = this;
switch (_that) {
case _Shipped():
return $default(_that.at,_that.there);case _:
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

@optionalTypeArgs TResult? whenOrNull<TResult extends Object?>(TResult? Function( DateTime at,  ISet<String> there)?  $default,) {final _that = this;
switch (_that) {
case _Shipped() when $default != null:
return $default(_that.at,_that.there);case _:
  return null;

}
}

}

/// @nodoc
@JsonSerializable()

class _Shipped extends Shipped {
  const _Shipped({required this.at, this.there = const ISetConst({})}): super._();
  factory _Shipped.fromJson(Map<String, dynamic> json) => _$ShippedFromJson(json);

@override final  DateTime at;
@override@JsonKey() final  ISet<String> there;

/// Create a copy of Shipped
/// with the given fields replaced by the non-null parameter values.
@override @JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
_$ShippedCopyWith<_Shipped> get copyWith => __$ShippedCopyWithImpl<_Shipped>(this, _$identity);

@override
Map<String, dynamic> toJson() {
  return _$ShippedToJson(this, );
}

@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is _Shipped&&(identical(other.at, at) || other.at == at)&&const DeepCollectionEquality().equals(other.there, there));
}

@JsonKey(includeFromJson: false, includeToJson: false)
@override
int get hashCode {
    return Object.hash(runtimeType,at,const DeepCollectionEquality().hash(there));
}

@override
String toString() {
    return 'Shipped(at: $at, there: $there)';
}


}

/// @nodoc
abstract mixin class _$ShippedCopyWith<$Res> implements $ShippedCopyWith<$Res> {
  factory _$ShippedCopyWith(_Shipped value, $Res Function(_Shipped) _then) = __$ShippedCopyWithImpl;
@override @useResult
$Res call({
 DateTime at, ISet<String> there
});




}
/// @nodoc
class __$ShippedCopyWithImpl<$Res>
    implements _$ShippedCopyWith<$Res> {
  __$ShippedCopyWithImpl(this._self, this._then);

  final _Shipped _self;
  final $Res Function(_Shipped) _then;

/// Create a copy of Shipped
/// with the given fields replaced by the non-null parameter values.
@override @pragma('vm:prefer-inline') $Res call({Object? at = null,Object? there = null,}) {
  return _then(_Shipped(
at: null == at ? _self.at : at // ignore: cast_nullable_to_non_nullable
as DateTime,there: null == there ? _self.there : there // ignore: cast_nullable_to_non_nullable
as ISet<String>,
  ));
}


}

// dart format on
