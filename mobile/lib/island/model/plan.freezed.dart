// GENERATED CODE - DO NOT MODIFY BY HAND
// coverage:ignore-file
// ignore_for_file: type=lint, type=warning, deprecated_member_use, deprecated_member_use_from_same_package
// ignore_for_file: unused_element, deprecated_member_use, deprecated_member_use_from_same_package, use_function_type_syntax_for_parameters, unnecessary_const, avoid_init_to_null, invalid_override_different_default_values_named, prefer_expression_function_bodies, annotate_overrides, invalid_annotation_target, unnecessary_question_mark

part of 'plan.dart';

// **************************************************************************
// FreezedGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// dart format off
T _$identity<T>(T value) => value;
/// @nodoc
mixin _$Side {

 String get publicKey; String get presharedKey; IList<String> get allowedIps; String? get endpoint;
/// Create a copy of Side
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$SideCopyWith<Side> get copyWith => _$SideCopyWithImpl<Side>(this as Side, _$identity);



@override
bool operator ==(Object other) {
  final _this = this as Side;
  return identical(this, other) || (other.runtimeType == runtimeType&&other is Side&&(identical(other.publicKey, _this.publicKey) || other.publicKey == _this.publicKey)&&(identical(other.presharedKey, _this.presharedKey) || other.presharedKey == _this.presharedKey)&&const DeepCollectionEquality().equals(other.allowedIps, _this.allowedIps)&&(identical(other.endpoint, _this.endpoint) || other.endpoint == _this.endpoint));
}


@override
int get hashCode {
  final _this = this as Side;
  return Object.hash(runtimeType,_this.publicKey,_this.presharedKey,const DeepCollectionEquality().hash(_this.allowedIps),_this.endpoint);
}

@override
String toString() {
  final _this = this as Side;
  return 'Side(publicKey: ${_this.publicKey}, presharedKey: ${_this.presharedKey}, allowedIps: ${_this.allowedIps}, endpoint: ${_this.endpoint})';
}


}

/// @nodoc
abstract mixin class $SideCopyWith<$Res>  {
  factory $SideCopyWith(Side value, $Res Function(Side) _then) = _$SideCopyWithImpl;
@useResult
$Res call({
 String publicKey, String presharedKey, IList<String> allowedIps, String? endpoint
});




}
/// @nodoc
class _$SideCopyWithImpl<$Res>
    implements $SideCopyWith<$Res> {
  _$SideCopyWithImpl(this._self, this._then);

  final Side _self;
  final $Res Function(Side) _then;

/// Create a copy of Side
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') @override $Res call({Object? publicKey = null,Object? presharedKey = null,Object? allowedIps = null,Object? endpoint = freezed,}) {
  return _then(Side(
publicKey: null == publicKey ? _self.publicKey : publicKey // ignore: cast_nullable_to_non_nullable
as String,presharedKey: null == presharedKey ? _self.presharedKey : presharedKey // ignore: cast_nullable_to_non_nullable
as String,allowedIps: null == allowedIps ? _self.allowedIps : allowedIps // ignore: cast_nullable_to_non_nullable
as IList<String>,endpoint: freezed == endpoint ? _self.endpoint : endpoint // ignore: cast_nullable_to_non_nullable
as String?,
  ));
}

}


/// Adds pattern-matching-related methods to [Side].
extension SidePatterns on Side {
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

@optionalTypeArgs TResult maybeMap<TResult extends Object?>(TResult Function( _Side value)?  $default,{required TResult orElse(),}){
final _that = this;
switch (_that) {
case _Side() when $default != null:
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

@optionalTypeArgs TResult map<TResult extends Object?>(TResult Function( _Side value)  $default,){
final _that = this;
switch (_that) {
case _Side():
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

@optionalTypeArgs TResult? mapOrNull<TResult extends Object?>(TResult? Function( _Side value)?  $default,){
final _that = this;
switch (_that) {
case _Side() when $default != null:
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

@optionalTypeArgs TResult maybeWhen<TResult extends Object?>(TResult Function( String publicKey,  String presharedKey,  IList<String> allowedIps,  String? endpoint)?  $default,{required TResult orElse(),}) {final _that = this;
switch (_that) {
case _Side() when $default != null:
return $default(_that.publicKey,_that.presharedKey,_that.allowedIps,_that.endpoint);case _:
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

@optionalTypeArgs TResult when<TResult extends Object?>(TResult Function( String publicKey,  String presharedKey,  IList<String> allowedIps,  String? endpoint)  $default,) {final _that = this;
switch (_that) {
case _Side():
return $default(_that.publicKey,_that.presharedKey,_that.allowedIps,_that.endpoint);case _:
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

@optionalTypeArgs TResult? whenOrNull<TResult extends Object?>(TResult? Function( String publicKey,  String presharedKey,  IList<String> allowedIps,  String? endpoint)?  $default,) {final _that = this;
switch (_that) {
case _Side() when $default != null:
return $default(_that.publicKey,_that.presharedKey,_that.allowedIps,_that.endpoint);case _:
  return null;

}
}

}

/// @nodoc


class _Side implements Side {
  const _Side({required this.publicKey, required this.presharedKey, required this.allowedIps, this.endpoint});
  

@override final  String publicKey;
@override final  String presharedKey;
@override final  IList<String> allowedIps;
@override final  String? endpoint;

/// Create a copy of Side
/// with the given fields replaced by the non-null parameter values.
@override @JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
_$SideCopyWith<_Side> get copyWith => __$SideCopyWithImpl<_Side>(this, _$identity);



@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is _Side&&(identical(other.publicKey, publicKey) || other.publicKey == publicKey)&&(identical(other.presharedKey, presharedKey) || other.presharedKey == presharedKey)&&const DeepCollectionEquality().equals(other.allowedIps, allowedIps)&&(identical(other.endpoint, endpoint) || other.endpoint == endpoint));
}


@override
int get hashCode {
    return Object.hash(runtimeType,publicKey,presharedKey,const DeepCollectionEquality().hash(allowedIps),endpoint);
}

@override
String toString() {
    return 'Side(publicKey: $publicKey, presharedKey: $presharedKey, allowedIps: $allowedIps, endpoint: $endpoint)';
}


}

/// @nodoc
abstract mixin class _$SideCopyWith<$Res> implements $SideCopyWith<$Res> {
  factory _$SideCopyWith(_Side value, $Res Function(_Side) _then) = __$SideCopyWithImpl;
@override @useResult
$Res call({
 String publicKey, String presharedKey, IList<String> allowedIps, String? endpoint
});




}
/// @nodoc
class __$SideCopyWithImpl<$Res>
    implements _$SideCopyWith<$Res> {
  __$SideCopyWithImpl(this._self, this._then);

  final _Side _self;
  final $Res Function(_Side) _then;

/// Create a copy of Side
/// with the given fields replaced by the non-null parameter values.
@override @pragma('vm:prefer-inline') $Res call({Object? publicKey = null,Object? presharedKey = null,Object? allowedIps = null,Object? endpoint = freezed,}) {
  return _then(_Side(
publicKey: null == publicKey ? _self.publicKey : publicKey // ignore: cast_nullable_to_non_nullable
as String,presharedKey: null == presharedKey ? _self.presharedKey : presharedKey // ignore: cast_nullable_to_non_nullable
as String,allowedIps: null == allowedIps ? _self.allowedIps : allowedIps // ignore: cast_nullable_to_non_nullable
as IList<String>,endpoint: freezed == endpoint ? _self.endpoint : endpoint // ignore: cast_nullable_to_non_nullable
as String?,
  ));
}


}

/// @nodoc
mixin _$Fellow {

 String get name; String get address; String get publicKey; String get presharedKey; String? get endpoint; bool get machine; IList<String> get candidates; Trial? get trial; DateTime? get leftAt;
/// Create a copy of Fellow
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$FellowCopyWith<Fellow> get copyWith => _$FellowCopyWithImpl<Fellow>(this as Fellow, _$identity);



@override
bool operator ==(Object other) {
  final _this = this as Fellow;
  return identical(this, other) || (other.runtimeType == runtimeType&&other is Fellow&&(identical(other.name, _this.name) || other.name == _this.name)&&(identical(other.address, _this.address) || other.address == _this.address)&&(identical(other.publicKey, _this.publicKey) || other.publicKey == _this.publicKey)&&(identical(other.presharedKey, _this.presharedKey) || other.presharedKey == _this.presharedKey)&&(identical(other.endpoint, _this.endpoint) || other.endpoint == _this.endpoint)&&(identical(other.machine, _this.machine) || other.machine == _this.machine)&&const DeepCollectionEquality().equals(other.candidates, _this.candidates)&&(identical(other.trial, _this.trial) || other.trial == _this.trial)&&(identical(other.leftAt, _this.leftAt) || other.leftAt == _this.leftAt));
}


@override
int get hashCode {
  final _this = this as Fellow;
  return Object.hash(runtimeType,_this.name,_this.address,_this.publicKey,_this.presharedKey,_this.endpoint,_this.machine,const DeepCollectionEquality().hash(_this.candidates),_this.trial,_this.leftAt);
}

@override
String toString() {
  final _this = this as Fellow;
  return 'Fellow(name: ${_this.name}, address: ${_this.address}, publicKey: ${_this.publicKey}, presharedKey: ${_this.presharedKey}, endpoint: ${_this.endpoint}, machine: ${_this.machine}, candidates: ${_this.candidates}, trial: ${_this.trial}, leftAt: ${_this.leftAt})';
}


}

/// @nodoc
abstract mixin class $FellowCopyWith<$Res>  {
  factory $FellowCopyWith(Fellow value, $Res Function(Fellow) _then) = _$FellowCopyWithImpl;
@useResult
$Res call({
 String name, String address, String publicKey, String presharedKey, String? endpoint, bool machine, IList<String> candidates, Trial? trial, DateTime? leftAt
});


$TrialCopyWith<$Res>? get trial;

}
/// @nodoc
class _$FellowCopyWithImpl<$Res>
    implements $FellowCopyWith<$Res> {
  _$FellowCopyWithImpl(this._self, this._then);

  final Fellow _self;
  final $Res Function(Fellow) _then;

/// Create a copy of Fellow
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') @override $Res call({Object? name = null,Object? address = null,Object? publicKey = null,Object? presharedKey = null,Object? endpoint = freezed,Object? machine = null,Object? candidates = null,Object? trial = freezed,Object? leftAt = freezed,}) {
  return _then(Fellow(
name: null == name ? _self.name : name // ignore: cast_nullable_to_non_nullable
as String,address: null == address ? _self.address : address // ignore: cast_nullable_to_non_nullable
as String,publicKey: null == publicKey ? _self.publicKey : publicKey // ignore: cast_nullable_to_non_nullable
as String,presharedKey: null == presharedKey ? _self.presharedKey : presharedKey // ignore: cast_nullable_to_non_nullable
as String,endpoint: freezed == endpoint ? _self.endpoint : endpoint // ignore: cast_nullable_to_non_nullable
as String?,machine: null == machine ? _self.machine : machine // ignore: cast_nullable_to_non_nullable
as bool,candidates: null == candidates ? _self.candidates : candidates // ignore: cast_nullable_to_non_nullable
as IList<String>,trial: freezed == trial ? _self.trial : trial // ignore: cast_nullable_to_non_nullable
as Trial?,leftAt: freezed == leftAt ? _self.leftAt : leftAt // ignore: cast_nullable_to_non_nullable
as DateTime?,
  ));
}
/// Create a copy of Fellow
/// with the given fields replaced by the non-null parameter values.
@override
@pragma('vm:prefer-inline')
$TrialCopyWith<$Res>? get trial {
    if (_self.trial == null) {
    return null;
  }

  return $TrialCopyWith<$Res>(_self.trial!, (value) {
    return _then(_self.copyWith(trial: value));
  });
}
}


/// Adds pattern-matching-related methods to [Fellow].
extension FellowPatterns on Fellow {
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

@optionalTypeArgs TResult maybeMap<TResult extends Object?>(TResult Function( _Fellow value)?  $default,{required TResult orElse(),}){
final _that = this;
switch (_that) {
case _Fellow() when $default != null:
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

@optionalTypeArgs TResult map<TResult extends Object?>(TResult Function( _Fellow value)  $default,){
final _that = this;
switch (_that) {
case _Fellow():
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

@optionalTypeArgs TResult? mapOrNull<TResult extends Object?>(TResult? Function( _Fellow value)?  $default,){
final _that = this;
switch (_that) {
case _Fellow() when $default != null:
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

@optionalTypeArgs TResult maybeWhen<TResult extends Object?>(TResult Function( String name,  String address,  String publicKey,  String presharedKey,  String? endpoint,  bool machine,  IList<String> candidates,  Trial? trial,  DateTime? leftAt)?  $default,{required TResult orElse(),}) {final _that = this;
switch (_that) {
case _Fellow() when $default != null:
return $default(_that.name,_that.address,_that.publicKey,_that.presharedKey,_that.endpoint,_that.machine,_that.candidates,_that.trial,_that.leftAt);case _:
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

@optionalTypeArgs TResult when<TResult extends Object?>(TResult Function( String name,  String address,  String publicKey,  String presharedKey,  String? endpoint,  bool machine,  IList<String> candidates,  Trial? trial,  DateTime? leftAt)  $default,) {final _that = this;
switch (_that) {
case _Fellow():
return $default(_that.name,_that.address,_that.publicKey,_that.presharedKey,_that.endpoint,_that.machine,_that.candidates,_that.trial,_that.leftAt);case _:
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

@optionalTypeArgs TResult? whenOrNull<TResult extends Object?>(TResult? Function( String name,  String address,  String publicKey,  String presharedKey,  String? endpoint,  bool machine,  IList<String> candidates,  Trial? trial,  DateTime? leftAt)?  $default,) {final _that = this;
switch (_that) {
case _Fellow() when $default != null:
return $default(_that.name,_that.address,_that.publicKey,_that.presharedKey,_that.endpoint,_that.machine,_that.candidates,_that.trial,_that.leftAt);case _:
  return null;

}
}

}

/// @nodoc


class _Fellow extends Fellow {
  const _Fellow({required this.name, required this.address, required this.publicKey, required this.presharedKey, this.endpoint, this.machine = false, this.candidates = const IListConst<String>([]), this.trial, this.leftAt}): super._();
  

@override final  String name;
@override final  String address;
@override final  String publicKey;
@override final  String presharedKey;
@override final  String? endpoint;
@override@JsonKey() final  bool machine;
@override@JsonKey() final  IList<String> candidates;
@override final  Trial? trial;
@override final  DateTime? leftAt;

/// Create a copy of Fellow
/// with the given fields replaced by the non-null parameter values.
@override @JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
_$FellowCopyWith<_Fellow> get copyWith => __$FellowCopyWithImpl<_Fellow>(this, _$identity);



@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is _Fellow&&(identical(other.name, name) || other.name == name)&&(identical(other.address, address) || other.address == address)&&(identical(other.publicKey, publicKey) || other.publicKey == publicKey)&&(identical(other.presharedKey, presharedKey) || other.presharedKey == presharedKey)&&(identical(other.endpoint, endpoint) || other.endpoint == endpoint)&&(identical(other.machine, machine) || other.machine == machine)&&const DeepCollectionEquality().equals(other.candidates, candidates)&&(identical(other.trial, trial) || other.trial == trial)&&(identical(other.leftAt, leftAt) || other.leftAt == leftAt));
}


@override
int get hashCode {
    return Object.hash(runtimeType,name,address,publicKey,presharedKey,endpoint,machine,const DeepCollectionEquality().hash(candidates),trial,leftAt);
}

@override
String toString() {
    return 'Fellow(name: $name, address: $address, publicKey: $publicKey, presharedKey: $presharedKey, endpoint: $endpoint, machine: $machine, candidates: $candidates, trial: $trial, leftAt: $leftAt)';
}


}

/// @nodoc
abstract mixin class _$FellowCopyWith<$Res> implements $FellowCopyWith<$Res> {
  factory _$FellowCopyWith(_Fellow value, $Res Function(_Fellow) _then) = __$FellowCopyWithImpl;
@override @useResult
$Res call({
 String name, String address, String publicKey, String presharedKey, String? endpoint, bool machine, IList<String> candidates, Trial? trial, DateTime? leftAt
});


@override $TrialCopyWith<$Res>? get trial;

}
/// @nodoc
class __$FellowCopyWithImpl<$Res>
    implements _$FellowCopyWith<$Res> {
  __$FellowCopyWithImpl(this._self, this._then);

  final _Fellow _self;
  final $Res Function(_Fellow) _then;

/// Create a copy of Fellow
/// with the given fields replaced by the non-null parameter values.
@override @pragma('vm:prefer-inline') $Res call({Object? name = null,Object? address = null,Object? publicKey = null,Object? presharedKey = null,Object? endpoint = freezed,Object? machine = null,Object? candidates = null,Object? trial = freezed,Object? leftAt = freezed,}) {
  return _then(_Fellow(
name: null == name ? _self.name : name // ignore: cast_nullable_to_non_nullable
as String,address: null == address ? _self.address : address // ignore: cast_nullable_to_non_nullable
as String,publicKey: null == publicKey ? _self.publicKey : publicKey // ignore: cast_nullable_to_non_nullable
as String,presharedKey: null == presharedKey ? _self.presharedKey : presharedKey // ignore: cast_nullable_to_non_nullable
as String,endpoint: freezed == endpoint ? _self.endpoint : endpoint // ignore: cast_nullable_to_non_nullable
as String?,machine: null == machine ? _self.machine : machine // ignore: cast_nullable_to_non_nullable
as bool,candidates: null == candidates ? _self.candidates : candidates // ignore: cast_nullable_to_non_nullable
as IList<String>,trial: freezed == trial ? _self.trial : trial // ignore: cast_nullable_to_non_nullable
as Trial?,leftAt: freezed == leftAt ? _self.leftAt : leftAt // ignore: cast_nullable_to_non_nullable
as DateTime?,
  ));
}

/// Create a copy of Fellow
/// with the given fields replaced by the non-null parameter values.
@override
@pragma('vm:prefer-inline')
$TrialCopyWith<$Res>? get trial {
    if (_self.trial == null) {
    return null;
  }

  return $TrialCopyWith<$Res>(_self.trial!, (value) {
    return _then(_self.copyWith(trial: value));
  });
}
}

/// @nodoc
mixin _$Plan {

 String get privateKey; String get address; int get prefix; String get dns; Side get hub; Side get edge; IList<Fellow> get neighbours; ISet<String> get direct; bool get hubFresh; bool get hubSeen; DateTime? get hubLast; bool get standby; IMap<String, int> get doors; IMap<String, int> get heard; IMap<String, int> get homeHeard; IList<Served> get services; String? get hubName; ISet<String> get listed; bool get listedFresh; DateTime? get locatedAt; IList<String> get locals; IList<String> get hubLocals; DateTime? get hubListedAt; DateTime? get upAt; String? get hubLocal; DateTime? get hubSince; IMap<String, String> get hubSilent; DateTime? get hubBack; IList<String>? get ownListed; String? get ownSeen; String get start; IMap<String, String> get starts;
/// Create a copy of Plan
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$PlanCopyWith<Plan> get copyWith => _$PlanCopyWithImpl<Plan>(this as Plan, _$identity);



@override
bool operator ==(Object other) {
  final _this = this as Plan;
  return identical(this, other) || (other.runtimeType == runtimeType&&other is Plan&&(identical(other.privateKey, _this.privateKey) || other.privateKey == _this.privateKey)&&(identical(other.address, _this.address) || other.address == _this.address)&&(identical(other.prefix, _this.prefix) || other.prefix == _this.prefix)&&(identical(other.dns, _this.dns) || other.dns == _this.dns)&&(identical(other.hub, _this.hub) || other.hub == _this.hub)&&(identical(other.edge, _this.edge) || other.edge == _this.edge)&&const DeepCollectionEquality().equals(other.neighbours, _this.neighbours)&&const DeepCollectionEquality().equals(other.direct, _this.direct)&&(identical(other.hubFresh, _this.hubFresh) || other.hubFresh == _this.hubFresh)&&(identical(other.hubSeen, _this.hubSeen) || other.hubSeen == _this.hubSeen)&&(identical(other.hubLast, _this.hubLast) || other.hubLast == _this.hubLast)&&(identical(other.standby, _this.standby) || other.standby == _this.standby)&&(identical(other.doors, _this.doors) || other.doors == _this.doors)&&(identical(other.heard, _this.heard) || other.heard == _this.heard)&&(identical(other.homeHeard, _this.homeHeard) || other.homeHeard == _this.homeHeard)&&const DeepCollectionEquality().equals(other.services, _this.services)&&(identical(other.hubName, _this.hubName) || other.hubName == _this.hubName)&&const DeepCollectionEquality().equals(other.listed, _this.listed)&&(identical(other.listedFresh, _this.listedFresh) || other.listedFresh == _this.listedFresh)&&(identical(other.locatedAt, _this.locatedAt) || other.locatedAt == _this.locatedAt)&&const DeepCollectionEquality().equals(other.locals, _this.locals)&&const DeepCollectionEquality().equals(other.hubLocals, _this.hubLocals)&&(identical(other.hubListedAt, _this.hubListedAt) || other.hubListedAt == _this.hubListedAt)&&(identical(other.upAt, _this.upAt) || other.upAt == _this.upAt)&&(identical(other.hubLocal, _this.hubLocal) || other.hubLocal == _this.hubLocal)&&(identical(other.hubSince, _this.hubSince) || other.hubSince == _this.hubSince)&&(identical(other.hubSilent, _this.hubSilent) || other.hubSilent == _this.hubSilent)&&(identical(other.hubBack, _this.hubBack) || other.hubBack == _this.hubBack)&&const DeepCollectionEquality().equals(other.ownListed, _this.ownListed)&&(identical(other.ownSeen, _this.ownSeen) || other.ownSeen == _this.ownSeen)&&(identical(other.start, _this.start) || other.start == _this.start)&&(identical(other.starts, _this.starts) || other.starts == _this.starts));
}


@override
int get hashCode {
  final _this = this as Plan;
  return Object.hashAll([runtimeType,_this.privateKey,_this.address,_this.prefix,_this.dns,_this.hub,_this.edge,const DeepCollectionEquality().hash(_this.neighbours),const DeepCollectionEquality().hash(_this.direct),_this.hubFresh,_this.hubSeen,_this.hubLast,_this.standby,_this.doors,_this.heard,_this.homeHeard,const DeepCollectionEquality().hash(_this.services),_this.hubName,const DeepCollectionEquality().hash(_this.listed),_this.listedFresh,_this.locatedAt,const DeepCollectionEquality().hash(_this.locals),const DeepCollectionEquality().hash(_this.hubLocals),_this.hubListedAt,_this.upAt,_this.hubLocal,_this.hubSince,_this.hubSilent,_this.hubBack,const DeepCollectionEquality().hash(_this.ownListed),_this.ownSeen,_this.start,_this.starts]);
}

@override
String toString() {
  final _this = this as Plan;
  return 'Plan(privateKey: ${_this.privateKey}, address: ${_this.address}, prefix: ${_this.prefix}, dns: ${_this.dns}, hub: ${_this.hub}, edge: ${_this.edge}, neighbours: ${_this.neighbours}, direct: ${_this.direct}, hubFresh: ${_this.hubFresh}, hubSeen: ${_this.hubSeen}, hubLast: ${_this.hubLast}, standby: ${_this.standby}, doors: ${_this.doors}, heard: ${_this.heard}, homeHeard: ${_this.homeHeard}, services: ${_this.services}, hubName: ${_this.hubName}, listed: ${_this.listed}, listedFresh: ${_this.listedFresh}, locatedAt: ${_this.locatedAt}, locals: ${_this.locals}, hubLocals: ${_this.hubLocals}, hubListedAt: ${_this.hubListedAt}, upAt: ${_this.upAt}, hubLocal: ${_this.hubLocal}, hubSince: ${_this.hubSince}, hubSilent: ${_this.hubSilent}, hubBack: ${_this.hubBack}, ownListed: ${_this.ownListed}, ownSeen: ${_this.ownSeen}, start: ${_this.start}, starts: ${_this.starts})';
}


}

/// @nodoc
abstract mixin class $PlanCopyWith<$Res>  {
  factory $PlanCopyWith(Plan value, $Res Function(Plan) _then) = _$PlanCopyWithImpl;
@useResult
$Res call({
 String privateKey, String address, int prefix, String dns, Side hub, Side edge, IList<Fellow> neighbours, ISet<String> direct, bool hubFresh, bool hubSeen, DateTime? hubLast, bool standby, IMap<String, int> doors, IMap<String, int> heard, IMap<String, int> homeHeard, IList<Served> services, String? hubName, ISet<String> listed, bool listedFresh, DateTime? locatedAt, IList<String> locals, IList<String> hubLocals, DateTime? hubListedAt, DateTime? upAt, String? hubLocal, DateTime? hubSince, IMap<String, String> hubSilent, DateTime? hubBack, IList<String>? ownListed, String? ownSeen, String start, IMap<String, String> starts
});


$SideCopyWith<$Res> get hub;$SideCopyWith<$Res> get edge;

}
/// @nodoc
class _$PlanCopyWithImpl<$Res>
    implements $PlanCopyWith<$Res> {
  _$PlanCopyWithImpl(this._self, this._then);

  final Plan _self;
  final $Res Function(Plan) _then;

/// Create a copy of Plan
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') @override $Res call({Object? privateKey = null,Object? address = null,Object? prefix = null,Object? dns = null,Object? hub = null,Object? edge = null,Object? neighbours = null,Object? direct = null,Object? hubFresh = null,Object? hubSeen = null,Object? hubLast = freezed,Object? standby = null,Object? doors = null,Object? heard = null,Object? homeHeard = null,Object? services = null,Object? hubName = freezed,Object? listed = null,Object? listedFresh = null,Object? locatedAt = freezed,Object? locals = null,Object? hubLocals = null,Object? hubListedAt = freezed,Object? upAt = freezed,Object? hubLocal = freezed,Object? hubSince = freezed,Object? hubSilent = null,Object? hubBack = freezed,Object? ownListed = freezed,Object? ownSeen = freezed,Object? start = null,Object? starts = null,}) {
  return _then(Plan(
privateKey: null == privateKey ? _self.privateKey : privateKey // ignore: cast_nullable_to_non_nullable
as String,address: null == address ? _self.address : address // ignore: cast_nullable_to_non_nullable
as String,prefix: null == prefix ? _self.prefix : prefix // ignore: cast_nullable_to_non_nullable
as int,dns: null == dns ? _self.dns : dns // ignore: cast_nullable_to_non_nullable
as String,hub: null == hub ? _self.hub : hub // ignore: cast_nullable_to_non_nullable
as Side,edge: null == edge ? _self.edge : edge // ignore: cast_nullable_to_non_nullable
as Side,neighbours: null == neighbours ? _self.neighbours : neighbours // ignore: cast_nullable_to_non_nullable
as IList<Fellow>,direct: null == direct ? _self.direct : direct // ignore: cast_nullable_to_non_nullable
as ISet<String>,hubFresh: null == hubFresh ? _self.hubFresh : hubFresh // ignore: cast_nullable_to_non_nullable
as bool,hubSeen: null == hubSeen ? _self.hubSeen : hubSeen // ignore: cast_nullable_to_non_nullable
as bool,hubLast: freezed == hubLast ? _self.hubLast : hubLast // ignore: cast_nullable_to_non_nullable
as DateTime?,standby: null == standby ? _self.standby : standby // ignore: cast_nullable_to_non_nullable
as bool,doors: null == doors ? _self.doors : doors // ignore: cast_nullable_to_non_nullable
as IMap<String, int>,heard: null == heard ? _self.heard : heard // ignore: cast_nullable_to_non_nullable
as IMap<String, int>,homeHeard: null == homeHeard ? _self.homeHeard : homeHeard // ignore: cast_nullable_to_non_nullable
as IMap<String, int>,services: null == services ? _self.services : services // ignore: cast_nullable_to_non_nullable
as IList<Served>,hubName: freezed == hubName ? _self.hubName : hubName // ignore: cast_nullable_to_non_nullable
as String?,listed: null == listed ? _self.listed : listed // ignore: cast_nullable_to_non_nullable
as ISet<String>,listedFresh: null == listedFresh ? _self.listedFresh : listedFresh // ignore: cast_nullable_to_non_nullable
as bool,locatedAt: freezed == locatedAt ? _self.locatedAt : locatedAt // ignore: cast_nullable_to_non_nullable
as DateTime?,locals: null == locals ? _self.locals : locals // ignore: cast_nullable_to_non_nullable
as IList<String>,hubLocals: null == hubLocals ? _self.hubLocals : hubLocals // ignore: cast_nullable_to_non_nullable
as IList<String>,hubListedAt: freezed == hubListedAt ? _self.hubListedAt : hubListedAt // ignore: cast_nullable_to_non_nullable
as DateTime?,upAt: freezed == upAt ? _self.upAt : upAt // ignore: cast_nullable_to_non_nullable
as DateTime?,hubLocal: freezed == hubLocal ? _self.hubLocal : hubLocal // ignore: cast_nullable_to_non_nullable
as String?,hubSince: freezed == hubSince ? _self.hubSince : hubSince // ignore: cast_nullable_to_non_nullable
as DateTime?,hubSilent: null == hubSilent ? _self.hubSilent : hubSilent // ignore: cast_nullable_to_non_nullable
as IMap<String, String>,hubBack: freezed == hubBack ? _self.hubBack : hubBack // ignore: cast_nullable_to_non_nullable
as DateTime?,ownListed: freezed == ownListed ? _self.ownListed : ownListed // ignore: cast_nullable_to_non_nullable
as IList<String>?,ownSeen: freezed == ownSeen ? _self.ownSeen : ownSeen // ignore: cast_nullable_to_non_nullable
as String?,start: null == start ? _self.start : start // ignore: cast_nullable_to_non_nullable
as String,starts: null == starts ? _self.starts : starts // ignore: cast_nullable_to_non_nullable
as IMap<String, String>,
  ));
}
/// Create a copy of Plan
/// with the given fields replaced by the non-null parameter values.
@override
@pragma('vm:prefer-inline')
$SideCopyWith<$Res> get hub {
  
  return $SideCopyWith<$Res>(_self.hub, (value) {
    return _then(_self.copyWith(hub: value));
  });
}/// Create a copy of Plan
/// with the given fields replaced by the non-null parameter values.
@override
@pragma('vm:prefer-inline')
$SideCopyWith<$Res> get edge {
  
  return $SideCopyWith<$Res>(_self.edge, (value) {
    return _then(_self.copyWith(edge: value));
  });
}
}


/// Adds pattern-matching-related methods to [Plan].
extension PlanPatterns on Plan {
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

@optionalTypeArgs TResult maybeMap<TResult extends Object?>(TResult Function( _Plan value)?  $default,{required TResult orElse(),}){
final _that = this;
switch (_that) {
case _Plan() when $default != null:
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

@optionalTypeArgs TResult map<TResult extends Object?>(TResult Function( _Plan value)  $default,){
final _that = this;
switch (_that) {
case _Plan():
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

@optionalTypeArgs TResult? mapOrNull<TResult extends Object?>(TResult? Function( _Plan value)?  $default,){
final _that = this;
switch (_that) {
case _Plan() when $default != null:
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

@optionalTypeArgs TResult maybeWhen<TResult extends Object?>(TResult Function( String privateKey,  String address,  int prefix,  String dns,  Side hub,  Side edge,  IList<Fellow> neighbours,  ISet<String> direct,  bool hubFresh,  bool hubSeen,  DateTime? hubLast,  bool standby,  IMap<String, int> doors,  IMap<String, int> heard,  IMap<String, int> homeHeard,  IList<Served> services,  String? hubName,  ISet<String> listed,  bool listedFresh,  DateTime? locatedAt,  IList<String> locals,  IList<String> hubLocals,  DateTime? hubListedAt,  DateTime? upAt,  String? hubLocal,  DateTime? hubSince,  IMap<String, String> hubSilent,  DateTime? hubBack,  IList<String>? ownListed,  String? ownSeen,  String start,  IMap<String, String> starts)?  $default,{required TResult orElse(),}) {final _that = this;
switch (_that) {
case _Plan() when $default != null:
return $default(_that.privateKey,_that.address,_that.prefix,_that.dns,_that.hub,_that.edge,_that.neighbours,_that.direct,_that.hubFresh,_that.hubSeen,_that.hubLast,_that.standby,_that.doors,_that.heard,_that.homeHeard,_that.services,_that.hubName,_that.listed,_that.listedFresh,_that.locatedAt,_that.locals,_that.hubLocals,_that.hubListedAt,_that.upAt,_that.hubLocal,_that.hubSince,_that.hubSilent,_that.hubBack,_that.ownListed,_that.ownSeen,_that.start,_that.starts);case _:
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

@optionalTypeArgs TResult when<TResult extends Object?>(TResult Function( String privateKey,  String address,  int prefix,  String dns,  Side hub,  Side edge,  IList<Fellow> neighbours,  ISet<String> direct,  bool hubFresh,  bool hubSeen,  DateTime? hubLast,  bool standby,  IMap<String, int> doors,  IMap<String, int> heard,  IMap<String, int> homeHeard,  IList<Served> services,  String? hubName,  ISet<String> listed,  bool listedFresh,  DateTime? locatedAt,  IList<String> locals,  IList<String> hubLocals,  DateTime? hubListedAt,  DateTime? upAt,  String? hubLocal,  DateTime? hubSince,  IMap<String, String> hubSilent,  DateTime? hubBack,  IList<String>? ownListed,  String? ownSeen,  String start,  IMap<String, String> starts)  $default,) {final _that = this;
switch (_that) {
case _Plan():
return $default(_that.privateKey,_that.address,_that.prefix,_that.dns,_that.hub,_that.edge,_that.neighbours,_that.direct,_that.hubFresh,_that.hubSeen,_that.hubLast,_that.standby,_that.doors,_that.heard,_that.homeHeard,_that.services,_that.hubName,_that.listed,_that.listedFresh,_that.locatedAt,_that.locals,_that.hubLocals,_that.hubListedAt,_that.upAt,_that.hubLocal,_that.hubSince,_that.hubSilent,_that.hubBack,_that.ownListed,_that.ownSeen,_that.start,_that.starts);case _:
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

@optionalTypeArgs TResult? whenOrNull<TResult extends Object?>(TResult? Function( String privateKey,  String address,  int prefix,  String dns,  Side hub,  Side edge,  IList<Fellow> neighbours,  ISet<String> direct,  bool hubFresh,  bool hubSeen,  DateTime? hubLast,  bool standby,  IMap<String, int> doors,  IMap<String, int> heard,  IMap<String, int> homeHeard,  IList<Served> services,  String? hubName,  ISet<String> listed,  bool listedFresh,  DateTime? locatedAt,  IList<String> locals,  IList<String> hubLocals,  DateTime? hubListedAt,  DateTime? upAt,  String? hubLocal,  DateTime? hubSince,  IMap<String, String> hubSilent,  DateTime? hubBack,  IList<String>? ownListed,  String? ownSeen,  String start,  IMap<String, String> starts)?  $default,) {final _that = this;
switch (_that) {
case _Plan() when $default != null:
return $default(_that.privateKey,_that.address,_that.prefix,_that.dns,_that.hub,_that.edge,_that.neighbours,_that.direct,_that.hubFresh,_that.hubSeen,_that.hubLast,_that.standby,_that.doors,_that.heard,_that.homeHeard,_that.services,_that.hubName,_that.listed,_that.listedFresh,_that.locatedAt,_that.locals,_that.hubLocals,_that.hubListedAt,_that.upAt,_that.hubLocal,_that.hubSince,_that.hubSilent,_that.hubBack,_that.ownListed,_that.ownSeen,_that.start,_that.starts);case _:
  return null;

}
}

}

/// @nodoc


class _Plan extends Plan {
  const _Plan({required this.privateKey, required this.address, required this.prefix, required this.dns, required this.hub, required this.edge, this.neighbours = const IListConst<Fellow>([]), this.direct = const ISetConst<String>({}), this.hubFresh = false, this.hubSeen = false, this.hubLast, this.standby = false, this.doors = const IMapConst<String, int>({}), this.heard = const IMapConst<String, int>({}), this.homeHeard = const IMapConst<String, int>({}), this.services = const IListConst<Served>([]), this.hubName, this.listed = const ISetConst<String>({}), this.listedFresh = false, this.locatedAt, this.locals = const IListConst<String>([]), this.hubLocals = const IListConst<String>([]), this.hubListedAt, this.upAt, this.hubLocal, this.hubSince, this.hubSilent = const IMapConst<String, String>({}), this.hubBack, this.ownListed, this.ownSeen, this.start = "", this.starts = const IMapConst<String, String>({})}): super._();
  

@override final  String privateKey;
@override final  String address;
@override final  int prefix;
@override final  String dns;
@override final  Side hub;
@override final  Side edge;
@override@JsonKey() final  IList<Fellow> neighbours;
@override@JsonKey() final  ISet<String> direct;
@override@JsonKey() final  bool hubFresh;
@override@JsonKey() final  bool hubSeen;
@override final  DateTime? hubLast;
@override@JsonKey() final  bool standby;
@override@JsonKey() final  IMap<String, int> doors;
@override@JsonKey() final  IMap<String, int> heard;
@override@JsonKey() final  IMap<String, int> homeHeard;
@override@JsonKey() final  IList<Served> services;
@override final  String? hubName;
@override@JsonKey() final  ISet<String> listed;
@override@JsonKey() final  bool listedFresh;
@override final  DateTime? locatedAt;
@override@JsonKey() final  IList<String> locals;
@override@JsonKey() final  IList<String> hubLocals;
@override final  DateTime? hubListedAt;
@override final  DateTime? upAt;
@override final  String? hubLocal;
@override final  DateTime? hubSince;
@override@JsonKey() final  IMap<String, String> hubSilent;
@override final  DateTime? hubBack;
@override final  IList<String>? ownListed;
@override final  String? ownSeen;
@override@JsonKey() final  String start;
@override@JsonKey() final  IMap<String, String> starts;

/// Create a copy of Plan
/// with the given fields replaced by the non-null parameter values.
@override @JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
_$PlanCopyWith<_Plan> get copyWith => __$PlanCopyWithImpl<_Plan>(this, _$identity);



@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is _Plan&&(identical(other.privateKey, privateKey) || other.privateKey == privateKey)&&(identical(other.address, address) || other.address == address)&&(identical(other.prefix, prefix) || other.prefix == prefix)&&(identical(other.dns, dns) || other.dns == dns)&&(identical(other.hub, hub) || other.hub == hub)&&(identical(other.edge, edge) || other.edge == edge)&&const DeepCollectionEquality().equals(other.neighbours, neighbours)&&const DeepCollectionEquality().equals(other.direct, direct)&&(identical(other.hubFresh, hubFresh) || other.hubFresh == hubFresh)&&(identical(other.hubSeen, hubSeen) || other.hubSeen == hubSeen)&&(identical(other.hubLast, hubLast) || other.hubLast == hubLast)&&(identical(other.standby, standby) || other.standby == standby)&&(identical(other.doors, doors) || other.doors == doors)&&(identical(other.heard, heard) || other.heard == heard)&&(identical(other.homeHeard, homeHeard) || other.homeHeard == homeHeard)&&const DeepCollectionEquality().equals(other.services, services)&&(identical(other.hubName, hubName) || other.hubName == hubName)&&const DeepCollectionEquality().equals(other.listed, listed)&&(identical(other.listedFresh, listedFresh) || other.listedFresh == listedFresh)&&(identical(other.locatedAt, locatedAt) || other.locatedAt == locatedAt)&&const DeepCollectionEquality().equals(other.locals, locals)&&const DeepCollectionEquality().equals(other.hubLocals, hubLocals)&&(identical(other.hubListedAt, hubListedAt) || other.hubListedAt == hubListedAt)&&(identical(other.upAt, upAt) || other.upAt == upAt)&&(identical(other.hubLocal, hubLocal) || other.hubLocal == hubLocal)&&(identical(other.hubSince, hubSince) || other.hubSince == hubSince)&&(identical(other.hubSilent, hubSilent) || other.hubSilent == hubSilent)&&(identical(other.hubBack, hubBack) || other.hubBack == hubBack)&&const DeepCollectionEquality().equals(other.ownListed, ownListed)&&(identical(other.ownSeen, ownSeen) || other.ownSeen == ownSeen)&&(identical(other.start, start) || other.start == start)&&(identical(other.starts, starts) || other.starts == starts));
}


@override
int get hashCode {
    return Object.hashAll([runtimeType,privateKey,address,prefix,dns,hub,edge,const DeepCollectionEquality().hash(neighbours),const DeepCollectionEquality().hash(direct),hubFresh,hubSeen,hubLast,standby,doors,heard,homeHeard,const DeepCollectionEquality().hash(services),hubName,const DeepCollectionEquality().hash(listed),listedFresh,locatedAt,const DeepCollectionEquality().hash(locals),const DeepCollectionEquality().hash(hubLocals),hubListedAt,upAt,hubLocal,hubSince,hubSilent,hubBack,const DeepCollectionEquality().hash(ownListed),ownSeen,start,starts]);
}

@override
String toString() {
    return 'Plan(privateKey: $privateKey, address: $address, prefix: $prefix, dns: $dns, hub: $hub, edge: $edge, neighbours: $neighbours, direct: $direct, hubFresh: $hubFresh, hubSeen: $hubSeen, hubLast: $hubLast, standby: $standby, doors: $doors, heard: $heard, homeHeard: $homeHeard, services: $services, hubName: $hubName, listed: $listed, listedFresh: $listedFresh, locatedAt: $locatedAt, locals: $locals, hubLocals: $hubLocals, hubListedAt: $hubListedAt, upAt: $upAt, hubLocal: $hubLocal, hubSince: $hubSince, hubSilent: $hubSilent, hubBack: $hubBack, ownListed: $ownListed, ownSeen: $ownSeen, start: $start, starts: $starts)';
}


}

/// @nodoc
abstract mixin class _$PlanCopyWith<$Res> implements $PlanCopyWith<$Res> {
  factory _$PlanCopyWith(_Plan value, $Res Function(_Plan) _then) = __$PlanCopyWithImpl;
@override @useResult
$Res call({
 String privateKey, String address, int prefix, String dns, Side hub, Side edge, IList<Fellow> neighbours, ISet<String> direct, bool hubFresh, bool hubSeen, DateTime? hubLast, bool standby, IMap<String, int> doors, IMap<String, int> heard, IMap<String, int> homeHeard, IList<Served> services, String? hubName, ISet<String> listed, bool listedFresh, DateTime? locatedAt, IList<String> locals, IList<String> hubLocals, DateTime? hubListedAt, DateTime? upAt, String? hubLocal, DateTime? hubSince, IMap<String, String> hubSilent, DateTime? hubBack, IList<String>? ownListed, String? ownSeen, String start, IMap<String, String> starts
});


@override $SideCopyWith<$Res> get hub;@override $SideCopyWith<$Res> get edge;

}
/// @nodoc
class __$PlanCopyWithImpl<$Res>
    implements _$PlanCopyWith<$Res> {
  __$PlanCopyWithImpl(this._self, this._then);

  final _Plan _self;
  final $Res Function(_Plan) _then;

/// Create a copy of Plan
/// with the given fields replaced by the non-null parameter values.
@override @pragma('vm:prefer-inline') $Res call({Object? privateKey = null,Object? address = null,Object? prefix = null,Object? dns = null,Object? hub = null,Object? edge = null,Object? neighbours = null,Object? direct = null,Object? hubFresh = null,Object? hubSeen = null,Object? hubLast = freezed,Object? standby = null,Object? doors = null,Object? heard = null,Object? homeHeard = null,Object? services = null,Object? hubName = freezed,Object? listed = null,Object? listedFresh = null,Object? locatedAt = freezed,Object? locals = null,Object? hubLocals = null,Object? hubListedAt = freezed,Object? upAt = freezed,Object? hubLocal = freezed,Object? hubSince = freezed,Object? hubSilent = null,Object? hubBack = freezed,Object? ownListed = freezed,Object? ownSeen = freezed,Object? start = null,Object? starts = null,}) {
  return _then(_Plan(
privateKey: null == privateKey ? _self.privateKey : privateKey // ignore: cast_nullable_to_non_nullable
as String,address: null == address ? _self.address : address // ignore: cast_nullable_to_non_nullable
as String,prefix: null == prefix ? _self.prefix : prefix // ignore: cast_nullable_to_non_nullable
as int,dns: null == dns ? _self.dns : dns // ignore: cast_nullable_to_non_nullable
as String,hub: null == hub ? _self.hub : hub // ignore: cast_nullable_to_non_nullable
as Side,edge: null == edge ? _self.edge : edge // ignore: cast_nullable_to_non_nullable
as Side,neighbours: null == neighbours ? _self.neighbours : neighbours // ignore: cast_nullable_to_non_nullable
as IList<Fellow>,direct: null == direct ? _self.direct : direct // ignore: cast_nullable_to_non_nullable
as ISet<String>,hubFresh: null == hubFresh ? _self.hubFresh : hubFresh // ignore: cast_nullable_to_non_nullable
as bool,hubSeen: null == hubSeen ? _self.hubSeen : hubSeen // ignore: cast_nullable_to_non_nullable
as bool,hubLast: freezed == hubLast ? _self.hubLast : hubLast // ignore: cast_nullable_to_non_nullable
as DateTime?,standby: null == standby ? _self.standby : standby // ignore: cast_nullable_to_non_nullable
as bool,doors: null == doors ? _self.doors : doors // ignore: cast_nullable_to_non_nullable
as IMap<String, int>,heard: null == heard ? _self.heard : heard // ignore: cast_nullable_to_non_nullable
as IMap<String, int>,homeHeard: null == homeHeard ? _self.homeHeard : homeHeard // ignore: cast_nullable_to_non_nullable
as IMap<String, int>,services: null == services ? _self.services : services // ignore: cast_nullable_to_non_nullable
as IList<Served>,hubName: freezed == hubName ? _self.hubName : hubName // ignore: cast_nullable_to_non_nullable
as String?,listed: null == listed ? _self.listed : listed // ignore: cast_nullable_to_non_nullable
as ISet<String>,listedFresh: null == listedFresh ? _self.listedFresh : listedFresh // ignore: cast_nullable_to_non_nullable
as bool,locatedAt: freezed == locatedAt ? _self.locatedAt : locatedAt // ignore: cast_nullable_to_non_nullable
as DateTime?,locals: null == locals ? _self.locals : locals // ignore: cast_nullable_to_non_nullable
as IList<String>,hubLocals: null == hubLocals ? _self.hubLocals : hubLocals // ignore: cast_nullable_to_non_nullable
as IList<String>,hubListedAt: freezed == hubListedAt ? _self.hubListedAt : hubListedAt // ignore: cast_nullable_to_non_nullable
as DateTime?,upAt: freezed == upAt ? _self.upAt : upAt // ignore: cast_nullable_to_non_nullable
as DateTime?,hubLocal: freezed == hubLocal ? _self.hubLocal : hubLocal // ignore: cast_nullable_to_non_nullable
as String?,hubSince: freezed == hubSince ? _self.hubSince : hubSince // ignore: cast_nullable_to_non_nullable
as DateTime?,hubSilent: null == hubSilent ? _self.hubSilent : hubSilent // ignore: cast_nullable_to_non_nullable
as IMap<String, String>,hubBack: freezed == hubBack ? _self.hubBack : hubBack // ignore: cast_nullable_to_non_nullable
as DateTime?,ownListed: freezed == ownListed ? _self.ownListed : ownListed // ignore: cast_nullable_to_non_nullable
as IList<String>?,ownSeen: freezed == ownSeen ? _self.ownSeen : ownSeen // ignore: cast_nullable_to_non_nullable
as String?,start: null == start ? _self.start : start // ignore: cast_nullable_to_non_nullable
as String,starts: null == starts ? _self.starts : starts // ignore: cast_nullable_to_non_nullable
as IMap<String, String>,
  ));
}

/// Create a copy of Plan
/// with the given fields replaced by the non-null parameter values.
@override
@pragma('vm:prefer-inline')
$SideCopyWith<$Res> get hub {
  
  return $SideCopyWith<$Res>(_self.hub, (value) {
    return _then(_self.copyWith(hub: value));
  });
}/// Create a copy of Plan
/// with the given fields replaced by the non-null parameter values.
@override
@pragma('vm:prefer-inline')
$SideCopyWith<$Res> get edge {
  
  return $SideCopyWith<$Res>(_self.edge, (value) {
    return _then(_self.copyWith(edge: value));
  });
}
}

/// @nodoc
mixin _$Moved {

 Plan get plan; IList<String> get home; IList<String> get back;
/// Create a copy of Moved
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$MovedCopyWith<Moved> get copyWith => _$MovedCopyWithImpl<Moved>(this as Moved, _$identity);



@override
bool operator ==(Object other) {
  final _this = this as Moved;
  return identical(this, other) || (other.runtimeType == runtimeType&&other is Moved&&(identical(other.plan, _this.plan) || other.plan == _this.plan)&&const DeepCollectionEquality().equals(other.home, _this.home)&&const DeepCollectionEquality().equals(other.back, _this.back));
}


@override
int get hashCode {
  final _this = this as Moved;
  return Object.hash(runtimeType,_this.plan,const DeepCollectionEquality().hash(_this.home),const DeepCollectionEquality().hash(_this.back));
}

@override
String toString() {
  final _this = this as Moved;
  return 'Moved(plan: ${_this.plan}, home: ${_this.home}, back: ${_this.back})';
}


}

/// @nodoc
abstract mixin class $MovedCopyWith<$Res>  {
  factory $MovedCopyWith(Moved value, $Res Function(Moved) _then) = _$MovedCopyWithImpl;
@useResult
$Res call({
 Plan plan, IList<String> home, IList<String> back
});


$PlanCopyWith<$Res> get plan;

}
/// @nodoc
class _$MovedCopyWithImpl<$Res>
    implements $MovedCopyWith<$Res> {
  _$MovedCopyWithImpl(this._self, this._then);

  final Moved _self;
  final $Res Function(Moved) _then;

/// Create a copy of Moved
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') @override $Res call({Object? plan = null,Object? home = null,Object? back = null,}) {
  return _then(Moved(
plan: null == plan ? _self.plan : plan // ignore: cast_nullable_to_non_nullable
as Plan,home: null == home ? _self.home : home // ignore: cast_nullable_to_non_nullable
as IList<String>,back: null == back ? _self.back : back // ignore: cast_nullable_to_non_nullable
as IList<String>,
  ));
}
/// Create a copy of Moved
/// with the given fields replaced by the non-null parameter values.
@override
@pragma('vm:prefer-inline')
$PlanCopyWith<$Res> get plan {
  
  return $PlanCopyWith<$Res>(_self.plan, (value) {
    return _then(_self.copyWith(plan: value));
  });
}
}


/// Adds pattern-matching-related methods to [Moved].
extension MovedPatterns on Moved {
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

@optionalTypeArgs TResult maybeMap<TResult extends Object?>(TResult Function( _Moved value)?  $default,{required TResult orElse(),}){
final _that = this;
switch (_that) {
case _Moved() when $default != null:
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

@optionalTypeArgs TResult map<TResult extends Object?>(TResult Function( _Moved value)  $default,){
final _that = this;
switch (_that) {
case _Moved():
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

@optionalTypeArgs TResult? mapOrNull<TResult extends Object?>(TResult? Function( _Moved value)?  $default,){
final _that = this;
switch (_that) {
case _Moved() when $default != null:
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

@optionalTypeArgs TResult maybeWhen<TResult extends Object?>(TResult Function( Plan plan,  IList<String> home,  IList<String> back)?  $default,{required TResult orElse(),}) {final _that = this;
switch (_that) {
case _Moved() when $default != null:
return $default(_that.plan,_that.home,_that.back);case _:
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

@optionalTypeArgs TResult when<TResult extends Object?>(TResult Function( Plan plan,  IList<String> home,  IList<String> back)  $default,) {final _that = this;
switch (_that) {
case _Moved():
return $default(_that.plan,_that.home,_that.back);case _:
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

@optionalTypeArgs TResult? whenOrNull<TResult extends Object?>(TResult? Function( Plan plan,  IList<String> home,  IList<String> back)?  $default,) {final _that = this;
switch (_that) {
case _Moved() when $default != null:
return $default(_that.plan,_that.home,_that.back);case _:
  return null;

}
}

}

/// @nodoc


class _Moved extends Moved {
  const _Moved({required this.plan, this.home = const IListConst<String>([]), this.back = const IListConst<String>([])}): super._();
  

@override final  Plan plan;
@override@JsonKey() final  IList<String> home;
@override@JsonKey() final  IList<String> back;

/// Create a copy of Moved
/// with the given fields replaced by the non-null parameter values.
@override @JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
_$MovedCopyWith<_Moved> get copyWith => __$MovedCopyWithImpl<_Moved>(this, _$identity);



@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is _Moved&&(identical(other.plan, plan) || other.plan == plan)&&const DeepCollectionEquality().equals(other.home, home)&&const DeepCollectionEquality().equals(other.back, back));
}


@override
int get hashCode {
    return Object.hash(runtimeType,plan,const DeepCollectionEquality().hash(home),const DeepCollectionEquality().hash(back));
}

@override
String toString() {
    return 'Moved(plan: $plan, home: $home, back: $back)';
}


}

/// @nodoc
abstract mixin class _$MovedCopyWith<$Res> implements $MovedCopyWith<$Res> {
  factory _$MovedCopyWith(_Moved value, $Res Function(_Moved) _then) = __$MovedCopyWithImpl;
@override @useResult
$Res call({
 Plan plan, IList<String> home, IList<String> back
});


@override $PlanCopyWith<$Res> get plan;

}
/// @nodoc
class __$MovedCopyWithImpl<$Res>
    implements _$MovedCopyWith<$Res> {
  __$MovedCopyWithImpl(this._self, this._then);

  final _Moved _self;
  final $Res Function(_Moved) _then;

/// Create a copy of Moved
/// with the given fields replaced by the non-null parameter values.
@override @pragma('vm:prefer-inline') $Res call({Object? plan = null,Object? home = null,Object? back = null,}) {
  return _then(_Moved(
plan: null == plan ? _self.plan : plan // ignore: cast_nullable_to_non_nullable
as Plan,home: null == home ? _self.home : home // ignore: cast_nullable_to_non_nullable
as IList<String>,back: null == back ? _self.back : back // ignore: cast_nullable_to_non_nullable
as IList<String>,
  ));
}

/// Create a copy of Moved
/// with the given fields replaced by the non-null parameter values.
@override
@pragma('vm:prefer-inline')
$PlanCopyWith<$Res> get plan {
  
  return $PlanCopyWith<$Res>(_self.plan, (value) {
    return _then(_self.copyWith(plan: value));
  });
}
}

// dart format on
