// GENERATED CODE - DO NOT MODIFY BY HAND
// coverage:ignore-file
// ignore_for_file: type=lint, type=warning, deprecated_member_use, deprecated_member_use_from_same_package
// ignore_for_file: unused_element, deprecated_member_use, deprecated_member_use_from_same_package, use_function_type_syntax_for_parameters, unnecessary_const, avoid_init_to_null, invalid_override_different_default_values_named, prefer_expression_function_bodies, annotate_overrides, invalid_annotation_target, unnecessary_question_mark

part of 'status.dart';

// **************************************************************************
// FreezedGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// dart format off
T _$identity<T>(T value) => value;
/// @nodoc
mixin _$FellowStatus {

 String get name; String get address; String get publicKey; bool get direct; bool get online; String? get endpoint; int get heard; bool get machine; bool get paired; bool get reachable; bool get throughEdge;
/// Create a copy of FellowStatus
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$FellowStatusCopyWith<FellowStatus> get copyWith => _$FellowStatusCopyWithImpl<FellowStatus>(this as FellowStatus, _$identity);



@override
bool operator ==(Object other) {
  final _this = this as FellowStatus;
  return identical(this, other) || (other.runtimeType == runtimeType&&other is FellowStatus&&(identical(other.name, _this.name) || other.name == _this.name)&&(identical(other.address, _this.address) || other.address == _this.address)&&(identical(other.publicKey, _this.publicKey) || other.publicKey == _this.publicKey)&&(identical(other.direct, _this.direct) || other.direct == _this.direct)&&(identical(other.online, _this.online) || other.online == _this.online)&&(identical(other.endpoint, _this.endpoint) || other.endpoint == _this.endpoint)&&(identical(other.heard, _this.heard) || other.heard == _this.heard)&&(identical(other.machine, _this.machine) || other.machine == _this.machine)&&(identical(other.paired, _this.paired) || other.paired == _this.paired)&&(identical(other.reachable, _this.reachable) || other.reachable == _this.reachable)&&(identical(other.throughEdge, _this.throughEdge) || other.throughEdge == _this.throughEdge));
}


@override
int get hashCode {
  final _this = this as FellowStatus;
  return Object.hash(runtimeType,_this.name,_this.address,_this.publicKey,_this.direct,_this.online,_this.endpoint,_this.heard,_this.machine,_this.paired,_this.reachable,_this.throughEdge);
}

@override
String toString() {
  final _this = this as FellowStatus;
  return 'FellowStatus(name: ${_this.name}, address: ${_this.address}, publicKey: ${_this.publicKey}, direct: ${_this.direct}, online: ${_this.online}, endpoint: ${_this.endpoint}, heard: ${_this.heard}, machine: ${_this.machine}, paired: ${_this.paired}, reachable: ${_this.reachable}, throughEdge: ${_this.throughEdge})';
}


}

/// @nodoc
abstract mixin class $FellowStatusCopyWith<$Res>  {
  factory $FellowStatusCopyWith(FellowStatus value, $Res Function(FellowStatus) _then) = _$FellowStatusCopyWithImpl;
@useResult
$Res call({
 String name, String address, String publicKey, bool direct, bool online, String? endpoint, int heard, bool machine, bool paired, bool reachable, bool throughEdge
});




}
/// @nodoc
class _$FellowStatusCopyWithImpl<$Res>
    implements $FellowStatusCopyWith<$Res> {
  _$FellowStatusCopyWithImpl(this._self, this._then);

  final FellowStatus _self;
  final $Res Function(FellowStatus) _then;

/// Create a copy of FellowStatus
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') @override $Res call({Object? name = null,Object? address = null,Object? publicKey = null,Object? direct = null,Object? online = null,Object? endpoint = freezed,Object? heard = null,Object? machine = null,Object? paired = null,Object? reachable = null,Object? throughEdge = null,}) {
  return _then(FellowStatus(
name: null == name ? _self.name : name // ignore: cast_nullable_to_non_nullable
as String,address: null == address ? _self.address : address // ignore: cast_nullable_to_non_nullable
as String,publicKey: null == publicKey ? _self.publicKey : publicKey // ignore: cast_nullable_to_non_nullable
as String,direct: null == direct ? _self.direct : direct // ignore: cast_nullable_to_non_nullable
as bool,online: null == online ? _self.online : online // ignore: cast_nullable_to_non_nullable
as bool,endpoint: freezed == endpoint ? _self.endpoint : endpoint // ignore: cast_nullable_to_non_nullable
as String?,heard: null == heard ? _self.heard : heard // ignore: cast_nullable_to_non_nullable
as int,machine: null == machine ? _self.machine : machine // ignore: cast_nullable_to_non_nullable
as bool,paired: null == paired ? _self.paired : paired // ignore: cast_nullable_to_non_nullable
as bool,reachable: null == reachable ? _self.reachable : reachable // ignore: cast_nullable_to_non_nullable
as bool,throughEdge: null == throughEdge ? _self.throughEdge : throughEdge // ignore: cast_nullable_to_non_nullable
as bool,
  ));
}

}


/// Adds pattern-matching-related methods to [FellowStatus].
extension FellowStatusPatterns on FellowStatus {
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

@optionalTypeArgs TResult maybeMap<TResult extends Object?>(TResult Function( _FellowStatus value)?  $default,{required TResult orElse(),}){
final _that = this;
switch (_that) {
case _FellowStatus() when $default != null:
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

@optionalTypeArgs TResult map<TResult extends Object?>(TResult Function( _FellowStatus value)  $default,){
final _that = this;
switch (_that) {
case _FellowStatus():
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

@optionalTypeArgs TResult? mapOrNull<TResult extends Object?>(TResult? Function( _FellowStatus value)?  $default,){
final _that = this;
switch (_that) {
case _FellowStatus() when $default != null:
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

@optionalTypeArgs TResult maybeWhen<TResult extends Object?>(TResult Function( String name,  String address,  String publicKey,  bool direct,  bool online,  String? endpoint,  int heard,  bool machine,  bool paired,  bool reachable,  bool throughEdge)?  $default,{required TResult orElse(),}) {final _that = this;
switch (_that) {
case _FellowStatus() when $default != null:
return $default(_that.name,_that.address,_that.publicKey,_that.direct,_that.online,_that.endpoint,_that.heard,_that.machine,_that.paired,_that.reachable,_that.throughEdge);case _:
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

@optionalTypeArgs TResult when<TResult extends Object?>(TResult Function( String name,  String address,  String publicKey,  bool direct,  bool online,  String? endpoint,  int heard,  bool machine,  bool paired,  bool reachable,  bool throughEdge)  $default,) {final _that = this;
switch (_that) {
case _FellowStatus():
return $default(_that.name,_that.address,_that.publicKey,_that.direct,_that.online,_that.endpoint,_that.heard,_that.machine,_that.paired,_that.reachable,_that.throughEdge);case _:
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

@optionalTypeArgs TResult? whenOrNull<TResult extends Object?>(TResult? Function( String name,  String address,  String publicKey,  bool direct,  bool online,  String? endpoint,  int heard,  bool machine,  bool paired,  bool reachable,  bool throughEdge)?  $default,) {final _that = this;
switch (_that) {
case _FellowStatus() when $default != null:
return $default(_that.name,_that.address,_that.publicKey,_that.direct,_that.online,_that.endpoint,_that.heard,_that.machine,_that.paired,_that.reachable,_that.throughEdge);case _:
  return null;

}
}

}

/// @nodoc


class _FellowStatus extends FellowStatus {
  const _FellowStatus({required this.name, required this.address, required this.publicKey, required this.direct, this.online = false, this.endpoint, this.heard = 0, this.machine = false, this.paired = false, this.reachable = true, this.throughEdge = false}): super._();
  

@override final  String name;
@override final  String address;
@override final  String publicKey;
@override final  bool direct;
@override@JsonKey() final  bool online;
@override final  String? endpoint;
@override@JsonKey() final  int heard;
@override@JsonKey() final  bool machine;
@override@JsonKey() final  bool paired;
@override@JsonKey() final  bool reachable;
@override@JsonKey() final  bool throughEdge;

/// Create a copy of FellowStatus
/// with the given fields replaced by the non-null parameter values.
@override @JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
_$FellowStatusCopyWith<_FellowStatus> get copyWith => __$FellowStatusCopyWithImpl<_FellowStatus>(this, _$identity);



@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is _FellowStatus&&(identical(other.name, name) || other.name == name)&&(identical(other.address, address) || other.address == address)&&(identical(other.publicKey, publicKey) || other.publicKey == publicKey)&&(identical(other.direct, direct) || other.direct == direct)&&(identical(other.online, online) || other.online == online)&&(identical(other.endpoint, endpoint) || other.endpoint == endpoint)&&(identical(other.heard, heard) || other.heard == heard)&&(identical(other.machine, machine) || other.machine == machine)&&(identical(other.paired, paired) || other.paired == paired)&&(identical(other.reachable, reachable) || other.reachable == reachable)&&(identical(other.throughEdge, throughEdge) || other.throughEdge == throughEdge));
}


@override
int get hashCode {
    return Object.hash(runtimeType,name,address,publicKey,direct,online,endpoint,heard,machine,paired,reachable,throughEdge);
}

@override
String toString() {
    return 'FellowStatus(name: $name, address: $address, publicKey: $publicKey, direct: $direct, online: $online, endpoint: $endpoint, heard: $heard, machine: $machine, paired: $paired, reachable: $reachable, throughEdge: $throughEdge)';
}


}

/// @nodoc
abstract mixin class _$FellowStatusCopyWith<$Res> implements $FellowStatusCopyWith<$Res> {
  factory _$FellowStatusCopyWith(_FellowStatus value, $Res Function(_FellowStatus) _then) = __$FellowStatusCopyWithImpl;
@override @useResult
$Res call({
 String name, String address, String publicKey, bool direct, bool online, String? endpoint, int heard, bool machine, bool paired, bool reachable, bool throughEdge
});




}
/// @nodoc
class __$FellowStatusCopyWithImpl<$Res>
    implements _$FellowStatusCopyWith<$Res> {
  __$FellowStatusCopyWithImpl(this._self, this._then);

  final _FellowStatus _self;
  final $Res Function(_FellowStatus) _then;

/// Create a copy of FellowStatus
/// with the given fields replaced by the non-null parameter values.
@override @pragma('vm:prefer-inline') $Res call({Object? name = null,Object? address = null,Object? publicKey = null,Object? direct = null,Object? online = null,Object? endpoint = freezed,Object? heard = null,Object? machine = null,Object? paired = null,Object? reachable = null,Object? throughEdge = null,}) {
  return _then(_FellowStatus(
name: null == name ? _self.name : name // ignore: cast_nullable_to_non_nullable
as String,address: null == address ? _self.address : address // ignore: cast_nullable_to_non_nullable
as String,publicKey: null == publicKey ? _self.publicKey : publicKey // ignore: cast_nullable_to_non_nullable
as String,direct: null == direct ? _self.direct : direct // ignore: cast_nullable_to_non_nullable
as bool,online: null == online ? _self.online : online // ignore: cast_nullable_to_non_nullable
as bool,endpoint: freezed == endpoint ? _self.endpoint : endpoint // ignore: cast_nullable_to_non_nullable
as String?,heard: null == heard ? _self.heard : heard // ignore: cast_nullable_to_non_nullable
as int,machine: null == machine ? _self.machine : machine // ignore: cast_nullable_to_non_nullable
as bool,paired: null == paired ? _self.paired : paired // ignore: cast_nullable_to_non_nullable
as bool,reachable: null == reachable ? _self.reachable : reachable // ignore: cast_nullable_to_non_nullable
as bool,throughEdge: null == throughEdge ? _self.throughEdge : throughEdge // ignore: cast_nullable_to_non_nullable
as bool,
  ));
}


}

/// @nodoc
mixin _$Status {





@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is Status);
}


@override
int get hashCode => runtimeType.hashCode;

@override
String toString() {
    return 'Status()';
}


}

/// @nodoc
class $StatusCopyWith<$Res>  {
$StatusCopyWith(Status _, $Res Function(Status) __);
}


/// Adds pattern-matching-related methods to [Status].
extension StatusPatterns on Status {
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

@optionalTypeArgs TResult maybeMap<TResult extends Object?>({TResult Function( StatusStopped value)?  stopped,TResult Function( StatusWorking value)?  working,TResult Function( StatusRunning value)?  running,required TResult orElse(),}){
final _that = this;
switch (_that) {
case StatusStopped() when stopped != null:
return stopped(_that);case StatusWorking() when working != null:
return working(_that);case StatusRunning() when running != null:
return running(_that);case _:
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

@optionalTypeArgs TResult map<TResult extends Object?>({required TResult Function( StatusStopped value)  stopped,required TResult Function( StatusWorking value)  working,required TResult Function( StatusRunning value)  running,}){
final _that = this;
switch (_that) {
case StatusStopped():
return stopped(_that);case StatusWorking():
return working(_that);case StatusRunning():
return running(_that);}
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

@optionalTypeArgs TResult? mapOrNull<TResult extends Object?>({TResult? Function( StatusStopped value)?  stopped,TResult? Function( StatusWorking value)?  working,TResult? Function( StatusRunning value)?  running,}){
final _that = this;
switch (_that) {
case StatusStopped() when stopped != null:
return stopped(_that);case StatusWorking() when working != null:
return working(_that);case StatusRunning() when running != null:
return running(_that);case _:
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

@optionalTypeArgs TResult maybeWhen<TResult extends Object?>({TResult Function()?  stopped,TResult Function( String what)?  working,TResult Function( String address,  String? hub,  int hubHeard,  bool home,  bool seen,  String? edge,  int edgeHeard,  IList<FellowStatus> fellows,  IMap<String, int> homeHeard,  IList<Served> services,  String? hubName,  String? failure,  String? pairing,  bool starting,  int attempt,  int retryAt)?  running,required TResult orElse(),}) {final _that = this;
switch (_that) {
case StatusStopped() when stopped != null:
return stopped();case StatusWorking() when working != null:
return working(_that.what);case StatusRunning() when running != null:
return running(_that.address,_that.hub,_that.hubHeard,_that.home,_that.seen,_that.edge,_that.edgeHeard,_that.fellows,_that.homeHeard,_that.services,_that.hubName,_that.failure,_that.pairing,_that.starting,_that.attempt,_that.retryAt);case _:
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

@optionalTypeArgs TResult when<TResult extends Object?>({required TResult Function()  stopped,required TResult Function( String what)  working,required TResult Function( String address,  String? hub,  int hubHeard,  bool home,  bool seen,  String? edge,  int edgeHeard,  IList<FellowStatus> fellows,  IMap<String, int> homeHeard,  IList<Served> services,  String? hubName,  String? failure,  String? pairing,  bool starting,  int attempt,  int retryAt)  running,}) {final _that = this;
switch (_that) {
case StatusStopped():
return stopped();case StatusWorking():
return working(_that.what);case StatusRunning():
return running(_that.address,_that.hub,_that.hubHeard,_that.home,_that.seen,_that.edge,_that.edgeHeard,_that.fellows,_that.homeHeard,_that.services,_that.hubName,_that.failure,_that.pairing,_that.starting,_that.attempt,_that.retryAt);}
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

@optionalTypeArgs TResult? whenOrNull<TResult extends Object?>({TResult? Function()?  stopped,TResult? Function( String what)?  working,TResult? Function( String address,  String? hub,  int hubHeard,  bool home,  bool seen,  String? edge,  int edgeHeard,  IList<FellowStatus> fellows,  IMap<String, int> homeHeard,  IList<Served> services,  String? hubName,  String? failure,  String? pairing,  bool starting,  int attempt,  int retryAt)?  running,}) {final _that = this;
switch (_that) {
case StatusStopped() when stopped != null:
return stopped();case StatusWorking() when working != null:
return working(_that.what);case StatusRunning() when running != null:
return running(_that.address,_that.hub,_that.hubHeard,_that.home,_that.seen,_that.edge,_that.edgeHeard,_that.fellows,_that.homeHeard,_that.services,_that.hubName,_that.failure,_that.pairing,_that.starting,_that.attempt,_that.retryAt);case _:
  return null;

}
}

}

/// @nodoc


class StatusStopped extends Status {
  const StatusStopped(): super._();
  






@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is StatusStopped);
}


@override
int get hashCode => runtimeType.hashCode;

@override
String toString() {
    return 'Status.stopped()';
}


}




/// @nodoc


class StatusWorking extends Status {
  const StatusWorking(this.what): super._();
  

 final  String what;

/// Create a copy of Status
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$StatusWorkingCopyWith<StatusWorking> get copyWith => _$StatusWorkingCopyWithImpl<StatusWorking>(this, _$identity);



@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is StatusWorking&&(identical(other.what, what) || other.what == what));
}


@override
int get hashCode {
    return Object.hash(runtimeType,what);
}

@override
String toString() {
    return 'Status.working(what: $what)';
}


}

/// @nodoc
abstract mixin class $StatusWorkingCopyWith<$Res> implements $StatusCopyWith<$Res> {
  factory $StatusWorkingCopyWith(StatusWorking value, $Res Function(StatusWorking) _then) = _$StatusWorkingCopyWithImpl;
@useResult
$Res call({
 String what
});




}
/// @nodoc
class _$StatusWorkingCopyWithImpl<$Res>
    implements $StatusWorkingCopyWith<$Res> {
  _$StatusWorkingCopyWithImpl(this._self, this._then);

  final StatusWorking _self;
  final $Res Function(StatusWorking) _then;

/// Create a copy of Status
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') $Res call({Object? what = null,}) {
  return _then(StatusWorking(
null == what ? _self.what : what // ignore: cast_nullable_to_non_nullable
as String,
  ));
}


}

/// @nodoc


class StatusRunning extends Status {
  const StatusRunning({required this.address, this.hub, this.hubHeard = 0, this.home = false, this.seen = false, this.edge, this.edgeHeard = 0, this.fellows = const IListConst<FellowStatus>([]), this.homeHeard = const IMapConst<String, int>({}), this.services = const IListConst<Served>([]), this.hubName, this.failure, this.pairing, this.starting = false, this.attempt = 0, this.retryAt = 0}): super._();
  

 final  String address;
 final  String? hub;
@JsonKey() final  int hubHeard;
@JsonKey() final  bool home;
@JsonKey() final  bool seen;
 final  String? edge;
@JsonKey() final  int edgeHeard;
@JsonKey() final  IList<FellowStatus> fellows;
@JsonKey() final  IMap<String, int> homeHeard;
@JsonKey() final  IList<Served> services;
 final  String? hubName;
 final  String? failure;
 final  String? pairing;
@JsonKey() final  bool starting;
@JsonKey() final  int attempt;
@JsonKey() final  int retryAt;

/// Create a copy of Status
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$StatusRunningCopyWith<StatusRunning> get copyWith => _$StatusRunningCopyWithImpl<StatusRunning>(this, _$identity);



@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is StatusRunning&&(identical(other.address, address) || other.address == address)&&(identical(other.hub, hub) || other.hub == hub)&&(identical(other.hubHeard, hubHeard) || other.hubHeard == hubHeard)&&(identical(other.home, home) || other.home == home)&&(identical(other.seen, seen) || other.seen == seen)&&(identical(other.edge, edge) || other.edge == edge)&&(identical(other.edgeHeard, edgeHeard) || other.edgeHeard == edgeHeard)&&const DeepCollectionEquality().equals(other.fellows, fellows)&&(identical(other.homeHeard, homeHeard) || other.homeHeard == homeHeard)&&const DeepCollectionEquality().equals(other.services, services)&&(identical(other.hubName, hubName) || other.hubName == hubName)&&(identical(other.failure, failure) || other.failure == failure)&&(identical(other.pairing, pairing) || other.pairing == pairing)&&(identical(other.starting, starting) || other.starting == starting)&&(identical(other.attempt, attempt) || other.attempt == attempt)&&(identical(other.retryAt, retryAt) || other.retryAt == retryAt));
}


@override
int get hashCode {
    return Object.hash(runtimeType,address,hub,hubHeard,home,seen,edge,edgeHeard,const DeepCollectionEquality().hash(fellows),homeHeard,const DeepCollectionEquality().hash(services),hubName,failure,pairing,starting,attempt,retryAt);
}

@override
String toString() {
    return 'Status.running(address: $address, hub: $hub, hubHeard: $hubHeard, home: $home, seen: $seen, edge: $edge, edgeHeard: $edgeHeard, fellows: $fellows, homeHeard: $homeHeard, services: $services, hubName: $hubName, failure: $failure, pairing: $pairing, starting: $starting, attempt: $attempt, retryAt: $retryAt)';
}


}

/// @nodoc
abstract mixin class $StatusRunningCopyWith<$Res> implements $StatusCopyWith<$Res> {
  factory $StatusRunningCopyWith(StatusRunning value, $Res Function(StatusRunning) _then) = _$StatusRunningCopyWithImpl;
@useResult
$Res call({
 String address, String? hub, int hubHeard, bool home, bool seen, String? edge, int edgeHeard, IList<FellowStatus> fellows, IMap<String, int> homeHeard, IList<Served> services, String? hubName, String? failure, String? pairing, bool starting, int attempt, int retryAt
});




}
/// @nodoc
class _$StatusRunningCopyWithImpl<$Res>
    implements $StatusRunningCopyWith<$Res> {
  _$StatusRunningCopyWithImpl(this._self, this._then);

  final StatusRunning _self;
  final $Res Function(StatusRunning) _then;

/// Create a copy of Status
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') $Res call({Object? address = null,Object? hub = freezed,Object? hubHeard = null,Object? home = null,Object? seen = null,Object? edge = freezed,Object? edgeHeard = null,Object? fellows = null,Object? homeHeard = null,Object? services = null,Object? hubName = freezed,Object? failure = freezed,Object? pairing = freezed,Object? starting = null,Object? attempt = null,Object? retryAt = null,}) {
  return _then(StatusRunning(
address: null == address ? _self.address : address // ignore: cast_nullable_to_non_nullable
as String,hub: freezed == hub ? _self.hub : hub // ignore: cast_nullable_to_non_nullable
as String?,hubHeard: null == hubHeard ? _self.hubHeard : hubHeard // ignore: cast_nullable_to_non_nullable
as int,home: null == home ? _self.home : home // ignore: cast_nullable_to_non_nullable
as bool,seen: null == seen ? _self.seen : seen // ignore: cast_nullable_to_non_nullable
as bool,edge: freezed == edge ? _self.edge : edge // ignore: cast_nullable_to_non_nullable
as String?,edgeHeard: null == edgeHeard ? _self.edgeHeard : edgeHeard // ignore: cast_nullable_to_non_nullable
as int,fellows: null == fellows ? _self.fellows : fellows // ignore: cast_nullable_to_non_nullable
as IList<FellowStatus>,homeHeard: null == homeHeard ? _self.homeHeard : homeHeard // ignore: cast_nullable_to_non_nullable
as IMap<String, int>,services: null == services ? _self.services : services // ignore: cast_nullable_to_non_nullable
as IList<Served>,hubName: freezed == hubName ? _self.hubName : hubName // ignore: cast_nullable_to_non_nullable
as String?,failure: freezed == failure ? _self.failure : failure // ignore: cast_nullable_to_non_nullable
as String?,pairing: freezed == pairing ? _self.pairing : pairing // ignore: cast_nullable_to_non_nullable
as String?,starting: null == starting ? _self.starting : starting // ignore: cast_nullable_to_non_nullable
as bool,attempt: null == attempt ? _self.attempt : attempt // ignore: cast_nullable_to_non_nullable
as int,retryAt: null == retryAt ? _self.retryAt : retryAt // ignore: cast_nullable_to_non_nullable
as int,
  ));
}


}

// dart format on
