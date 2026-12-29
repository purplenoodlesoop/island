// GENERATED CODE - DO NOT MODIFY BY HAND
// coverage:ignore-file
// ignore_for_file: type=lint, type=warning, deprecated_member_use, deprecated_member_use_from_same_package
// ignore_for_file: unused_element, deprecated_member_use, deprecated_member_use_from_same_package, use_function_type_syntax_for_parameters, unnecessary_const, avoid_init_to_null, invalid_override_different_default_values_named, prefer_expression_function_bodies, annotate_overrides, invalid_annotation_target, unnecessary_question_mark

part of 'way.dart';

// **************************************************************************
// FreezedGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// dart format off
T _$identity<T>(T value) => value;
/// @nodoc
mixin _$Way {

 TunnelState? get tunnel; ExtensionPhase? get extension; bool get turning; bool get starting; bool get home; int get attempt; String? get hub; String? get failure; String? get pairing; ISet<String> get direct; ISet<String> get throughEdge;
/// Create a copy of Way
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$WayCopyWith<Way> get copyWith => _$WayCopyWithImpl<Way>(this as Way, _$identity);



@override
bool operator ==(Object other) {
  final _this = this as Way;
  return identical(this, other) || (other.runtimeType == runtimeType&&other is Way&&(identical(other.tunnel, _this.tunnel) || other.tunnel == _this.tunnel)&&(identical(other.extension, _this.extension) || other.extension == _this.extension)&&(identical(other.turning, _this.turning) || other.turning == _this.turning)&&(identical(other.starting, _this.starting) || other.starting == _this.starting)&&(identical(other.home, _this.home) || other.home == _this.home)&&(identical(other.attempt, _this.attempt) || other.attempt == _this.attempt)&&(identical(other.hub, _this.hub) || other.hub == _this.hub)&&(identical(other.failure, _this.failure) || other.failure == _this.failure)&&(identical(other.pairing, _this.pairing) || other.pairing == _this.pairing)&&const DeepCollectionEquality().equals(other.direct, _this.direct)&&const DeepCollectionEquality().equals(other.throughEdge, _this.throughEdge));
}


@override
int get hashCode {
  final _this = this as Way;
  return Object.hash(runtimeType,_this.tunnel,_this.extension,_this.turning,_this.starting,_this.home,_this.attempt,_this.hub,_this.failure,_this.pairing,const DeepCollectionEquality().hash(_this.direct),const DeepCollectionEquality().hash(_this.throughEdge));
}

@override
String toString() {
  final _this = this as Way;
  return 'Way(tunnel: ${_this.tunnel}, extension: ${_this.extension}, turning: ${_this.turning}, starting: ${_this.starting}, home: ${_this.home}, attempt: ${_this.attempt}, hub: ${_this.hub}, failure: ${_this.failure}, pairing: ${_this.pairing}, direct: ${_this.direct}, throughEdge: ${_this.throughEdge})';
}


}

/// @nodoc
abstract mixin class $WayCopyWith<$Res>  {
  factory $WayCopyWith(Way value, $Res Function(Way) _then) = _$WayCopyWithImpl;
@useResult
$Res call({
 TunnelState? tunnel, ExtensionPhase? extension, bool turning, bool starting, bool home, int attempt, String? hub, String? failure, String? pairing, ISet<String> direct, ISet<String> throughEdge
});




}
/// @nodoc
class _$WayCopyWithImpl<$Res>
    implements $WayCopyWith<$Res> {
  _$WayCopyWithImpl(this._self, this._then);

  final Way _self;
  final $Res Function(Way) _then;

/// Create a copy of Way
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') @override $Res call({Object? tunnel = freezed,Object? extension = freezed,Object? turning = null,Object? starting = null,Object? home = null,Object? attempt = null,Object? hub = freezed,Object? failure = freezed,Object? pairing = freezed,Object? direct = null,Object? throughEdge = null,}) {
  return _then(Way(
tunnel: freezed == tunnel ? _self.tunnel : tunnel // ignore: cast_nullable_to_non_nullable
as TunnelState?,extension: freezed == extension ? _self.extension : extension // ignore: cast_nullable_to_non_nullable
as ExtensionPhase?,turning: null == turning ? _self.turning : turning // ignore: cast_nullable_to_non_nullable
as bool,starting: null == starting ? _self.starting : starting // ignore: cast_nullable_to_non_nullable
as bool,home: null == home ? _self.home : home // ignore: cast_nullable_to_non_nullable
as bool,attempt: null == attempt ? _self.attempt : attempt // ignore: cast_nullable_to_non_nullable
as int,hub: freezed == hub ? _self.hub : hub // ignore: cast_nullable_to_non_nullable
as String?,failure: freezed == failure ? _self.failure : failure // ignore: cast_nullable_to_non_nullable
as String?,pairing: freezed == pairing ? _self.pairing : pairing // ignore: cast_nullable_to_non_nullable
as String?,direct: null == direct ? _self.direct : direct // ignore: cast_nullable_to_non_nullable
as ISet<String>,throughEdge: null == throughEdge ? _self.throughEdge : throughEdge // ignore: cast_nullable_to_non_nullable
as ISet<String>,
  ));
}

}


/// Adds pattern-matching-related methods to [Way].
extension WayPatterns on Way {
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

@optionalTypeArgs TResult maybeMap<TResult extends Object?>(TResult Function( _Way value)?  $default,{required TResult orElse(),}){
final _that = this;
switch (_that) {
case _Way() when $default != null:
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

@optionalTypeArgs TResult map<TResult extends Object?>(TResult Function( _Way value)  $default,){
final _that = this;
switch (_that) {
case _Way():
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

@optionalTypeArgs TResult? mapOrNull<TResult extends Object?>(TResult? Function( _Way value)?  $default,){
final _that = this;
switch (_that) {
case _Way() when $default != null:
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

@optionalTypeArgs TResult maybeWhen<TResult extends Object?>(TResult Function( TunnelState? tunnel,  ExtensionPhase? extension,  bool turning,  bool starting,  bool home,  int attempt,  String? hub,  String? failure,  String? pairing,  ISet<String> direct,  ISet<String> throughEdge)?  $default,{required TResult orElse(),}) {final _that = this;
switch (_that) {
case _Way() when $default != null:
return $default(_that.tunnel,_that.extension,_that.turning,_that.starting,_that.home,_that.attempt,_that.hub,_that.failure,_that.pairing,_that.direct,_that.throughEdge);case _:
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

@optionalTypeArgs TResult when<TResult extends Object?>(TResult Function( TunnelState? tunnel,  ExtensionPhase? extension,  bool turning,  bool starting,  bool home,  int attempt,  String? hub,  String? failure,  String? pairing,  ISet<String> direct,  ISet<String> throughEdge)  $default,) {final _that = this;
switch (_that) {
case _Way():
return $default(_that.tunnel,_that.extension,_that.turning,_that.starting,_that.home,_that.attempt,_that.hub,_that.failure,_that.pairing,_that.direct,_that.throughEdge);case _:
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

@optionalTypeArgs TResult? whenOrNull<TResult extends Object?>(TResult? Function( TunnelState? tunnel,  ExtensionPhase? extension,  bool turning,  bool starting,  bool home,  int attempt,  String? hub,  String? failure,  String? pairing,  ISet<String> direct,  ISet<String> throughEdge)?  $default,) {final _that = this;
switch (_that) {
case _Way() when $default != null:
return $default(_that.tunnel,_that.extension,_that.turning,_that.starting,_that.home,_that.attempt,_that.hub,_that.failure,_that.pairing,_that.direct,_that.throughEdge);case _:
  return null;

}
}

}

/// @nodoc


class _Way extends Way {
  const _Way({required this.tunnel, required this.extension, this.turning = false, this.starting = false, this.home = false, this.attempt = 0, this.hub, this.failure, this.pairing, this.direct = const ISetConst<String>({}), this.throughEdge = const ISetConst<String>({})}): super._();
  

@override final  TunnelState? tunnel;
@override final  ExtensionPhase? extension;
@override@JsonKey() final  bool turning;
@override@JsonKey() final  bool starting;
@override@JsonKey() final  bool home;
@override@JsonKey() final  int attempt;
@override final  String? hub;
@override final  String? failure;
@override final  String? pairing;
@override@JsonKey() final  ISet<String> direct;
@override@JsonKey() final  ISet<String> throughEdge;

/// Create a copy of Way
/// with the given fields replaced by the non-null parameter values.
@override @JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
_$WayCopyWith<_Way> get copyWith => __$WayCopyWithImpl<_Way>(this, _$identity);



@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is _Way&&(identical(other.tunnel, tunnel) || other.tunnel == tunnel)&&(identical(other.extension, extension) || other.extension == extension)&&(identical(other.turning, turning) || other.turning == turning)&&(identical(other.starting, starting) || other.starting == starting)&&(identical(other.home, home) || other.home == home)&&(identical(other.attempt, attempt) || other.attempt == attempt)&&(identical(other.hub, hub) || other.hub == hub)&&(identical(other.failure, failure) || other.failure == failure)&&(identical(other.pairing, pairing) || other.pairing == pairing)&&const DeepCollectionEquality().equals(other.direct, direct)&&const DeepCollectionEquality().equals(other.throughEdge, throughEdge));
}


@override
int get hashCode {
    return Object.hash(runtimeType,tunnel,extension,turning,starting,home,attempt,hub,failure,pairing,const DeepCollectionEquality().hash(direct),const DeepCollectionEquality().hash(throughEdge));
}

@override
String toString() {
    return 'Way(tunnel: $tunnel, extension: $extension, turning: $turning, starting: $starting, home: $home, attempt: $attempt, hub: $hub, failure: $failure, pairing: $pairing, direct: $direct, throughEdge: $throughEdge)';
}


}

/// @nodoc
abstract mixin class _$WayCopyWith<$Res> implements $WayCopyWith<$Res> {
  factory _$WayCopyWith(_Way value, $Res Function(_Way) _then) = __$WayCopyWithImpl;
@override @useResult
$Res call({
 TunnelState? tunnel, ExtensionPhase? extension, bool turning, bool starting, bool home, int attempt, String? hub, String? failure, String? pairing, ISet<String> direct, ISet<String> throughEdge
});




}
/// @nodoc
class __$WayCopyWithImpl<$Res>
    implements _$WayCopyWith<$Res> {
  __$WayCopyWithImpl(this._self, this._then);

  final _Way _self;
  final $Res Function(_Way) _then;

/// Create a copy of Way
/// with the given fields replaced by the non-null parameter values.
@override @pragma('vm:prefer-inline') $Res call({Object? tunnel = freezed,Object? extension = freezed,Object? turning = null,Object? starting = null,Object? home = null,Object? attempt = null,Object? hub = freezed,Object? failure = freezed,Object? pairing = freezed,Object? direct = null,Object? throughEdge = null,}) {
  return _then(_Way(
tunnel: freezed == tunnel ? _self.tunnel : tunnel // ignore: cast_nullable_to_non_nullable
as TunnelState?,extension: freezed == extension ? _self.extension : extension // ignore: cast_nullable_to_non_nullable
as ExtensionPhase?,turning: null == turning ? _self.turning : turning // ignore: cast_nullable_to_non_nullable
as bool,starting: null == starting ? _self.starting : starting // ignore: cast_nullable_to_non_nullable
as bool,home: null == home ? _self.home : home // ignore: cast_nullable_to_non_nullable
as bool,attempt: null == attempt ? _self.attempt : attempt // ignore: cast_nullable_to_non_nullable
as int,hub: freezed == hub ? _self.hub : hub // ignore: cast_nullable_to_non_nullable
as String?,failure: freezed == failure ? _self.failure : failure // ignore: cast_nullable_to_non_nullable
as String?,pairing: freezed == pairing ? _self.pairing : pairing // ignore: cast_nullable_to_non_nullable
as String?,direct: null == direct ? _self.direct : direct // ignore: cast_nullable_to_non_nullable
as ISet<String>,throughEdge: null == throughEdge ? _self.throughEdge : throughEdge // ignore: cast_nullable_to_non_nullable
as ISet<String>,
  ));
}


}

// dart format on
