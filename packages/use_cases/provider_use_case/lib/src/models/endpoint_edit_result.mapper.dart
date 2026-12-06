// coverage:ignore-file
// GENERATED CODE - DO NOT MODIFY BY HAND
// dart format off
// ignore_for_file: type=lint
// ignore_for_file: invalid_use_of_protected_member
// ignore_for_file: unused_element, unnecessary_cast, override_on_non_overriding_member
// ignore_for_file: strict_raw_type, inference_failure_on_untyped_parameter

part of 'endpoint_edit_result.dart';

class EndpointSavedMapper extends ClassMapperBase<EndpointSaved> {
  EndpointSavedMapper._();

  static EndpointSavedMapper? _instance;
  static EndpointSavedMapper ensureInitialized() {
    if (_instance == null) {
      MapperContainer.globals.use(_instance = EndpointSavedMapper._());
    }
    return _instance!;
  }

  @override
  final String id = 'EndpointSaved';

  static String _$id(EndpointSaved v) => v.id;
  static const Field<EndpointSaved, String> _f$id = Field('id', _$id);

  @override
  final MappableFields<EndpointSaved> fields = const {#id: _f$id};

  static EndpointSaved _instantiate(DecodingData data) {
    return EndpointSaved(data.dec(_f$id));
  }

  @override
  final Function instantiate = _instantiate;

  static EndpointSaved fromMap(Map<String, dynamic> map) {
    return ensureInitialized().decodeMap<EndpointSaved>(map);
  }

  static EndpointSaved fromJson(String json) {
    return ensureInitialized().decodeJson<EndpointSaved>(json);
  }
}

mixin EndpointSavedMappable {
  String toJson() {
    return EndpointSavedMapper.ensureInitialized().encodeJson<EndpointSaved>(
      this as EndpointSaved,
    );
  }

  Map<String, dynamic> toMap() {
    return EndpointSavedMapper.ensureInitialized().encodeMap<EndpointSaved>(
      this as EndpointSaved,
    );
  }

  EndpointSavedCopyWith<EndpointSaved, EndpointSaved, EndpointSaved>
  get copyWith => _EndpointSavedCopyWithImpl<EndpointSaved, EndpointSaved>(
    this as EndpointSaved,
    $identity,
    $identity,
  );
  @override
  String toString() {
    return EndpointSavedMapper.ensureInitialized().stringifyValue(
      this as EndpointSaved,
    );
  }

  @override
  bool operator ==(Object other) {
    return EndpointSavedMapper.ensureInitialized().equalsValue(
      this as EndpointSaved,
      other,
    );
  }

  @override
  int get hashCode {
    return EndpointSavedMapper.ensureInitialized().hashValue(
      this as EndpointSaved,
    );
  }
}

extension EndpointSavedValueCopy<$R, $Out>
    on ObjectCopyWith<$R, EndpointSaved, $Out> {
  EndpointSavedCopyWith<$R, EndpointSaved, $Out> get $asEndpointSaved =>
      $base.as((v, t, t2) => _EndpointSavedCopyWithImpl<$R, $Out>(v, t, t2));
}

abstract class EndpointSavedCopyWith<$R, $In extends EndpointSaved, $Out>
    implements ClassCopyWith<$R, $In, $Out> {
  $R call({String? id});
  EndpointSavedCopyWith<$R2, $In, $Out2> $chain<$R2, $Out2>(Then<$Out2, $R2> t);
}

class _EndpointSavedCopyWithImpl<$R, $Out>
    extends ClassCopyWithBase<$R, EndpointSaved, $Out>
    implements EndpointSavedCopyWith<$R, EndpointSaved, $Out> {
  _EndpointSavedCopyWithImpl(super.value, super.then, super.then2);

  @override
  late final ClassMapperBase<EndpointSaved> $mapper =
      EndpointSavedMapper.ensureInitialized();
  @override
  $R call({String? id}) => $apply(FieldCopyWithData({if (id != null) #id: id}));
  @override
  EndpointSaved $make(CopyWithData data) =>
      EndpointSaved(data.get(#id, or: $value.id));

  @override
  EndpointSavedCopyWith<$R2, EndpointSaved, $Out2> $chain<$R2, $Out2>(
    Then<$Out2, $R2> t,
  ) => _EndpointSavedCopyWithImpl<$R2, $Out2>($value, $cast, t);
}

class EndpointSaveRejectedMapper extends ClassMapperBase<EndpointSaveRejected> {
  EndpointSaveRejectedMapper._();

  static EndpointSaveRejectedMapper? _instance;
  static EndpointSaveRejectedMapper ensureInitialized() {
    if (_instance == null) {
      MapperContainer.globals.use(_instance = EndpointSaveRejectedMapper._());
    }
    return _instance!;
  }

  @override
  final String id = 'EndpointSaveRejected';

  static String _$message(EndpointSaveRejected v) => v.message;
  static const Field<EndpointSaveRejected, String> _f$message = Field(
    'message',
    _$message,
  );

  @override
  final MappableFields<EndpointSaveRejected> fields = const {
    #message: _f$message,
  };

  static EndpointSaveRejected _instantiate(DecodingData data) {
    return EndpointSaveRejected(data.dec(_f$message));
  }

  @override
  final Function instantiate = _instantiate;

  static EndpointSaveRejected fromMap(Map<String, dynamic> map) {
    return ensureInitialized().decodeMap<EndpointSaveRejected>(map);
  }

  static EndpointSaveRejected fromJson(String json) {
    return ensureInitialized().decodeJson<EndpointSaveRejected>(json);
  }
}

mixin EndpointSaveRejectedMappable {
  String toJson() {
    return EndpointSaveRejectedMapper.ensureInitialized()
        .encodeJson<EndpointSaveRejected>(this as EndpointSaveRejected);
  }

  Map<String, dynamic> toMap() {
    return EndpointSaveRejectedMapper.ensureInitialized()
        .encodeMap<EndpointSaveRejected>(this as EndpointSaveRejected);
  }

  EndpointSaveRejectedCopyWith<
    EndpointSaveRejected,
    EndpointSaveRejected,
    EndpointSaveRejected
  >
  get copyWith =>
      _EndpointSaveRejectedCopyWithImpl<
        EndpointSaveRejected,
        EndpointSaveRejected
      >(this as EndpointSaveRejected, $identity, $identity);
  @override
  String toString() {
    return EndpointSaveRejectedMapper.ensureInitialized().stringifyValue(
      this as EndpointSaveRejected,
    );
  }

  @override
  bool operator ==(Object other) {
    return EndpointSaveRejectedMapper.ensureInitialized().equalsValue(
      this as EndpointSaveRejected,
      other,
    );
  }

  @override
  int get hashCode {
    return EndpointSaveRejectedMapper.ensureInitialized().hashValue(
      this as EndpointSaveRejected,
    );
  }
}

extension EndpointSaveRejectedValueCopy<$R, $Out>
    on ObjectCopyWith<$R, EndpointSaveRejected, $Out> {
  EndpointSaveRejectedCopyWith<$R, EndpointSaveRejected, $Out>
  get $asEndpointSaveRejected => $base.as(
    (v, t, t2) => _EndpointSaveRejectedCopyWithImpl<$R, $Out>(v, t, t2),
  );
}

abstract class EndpointSaveRejectedCopyWith<
  $R,
  $In extends EndpointSaveRejected,
  $Out
>
    implements ClassCopyWith<$R, $In, $Out> {
  $R call({String? message});
  EndpointSaveRejectedCopyWith<$R2, $In, $Out2> $chain<$R2, $Out2>(
    Then<$Out2, $R2> t,
  );
}

class _EndpointSaveRejectedCopyWithImpl<$R, $Out>
    extends ClassCopyWithBase<$R, EndpointSaveRejected, $Out>
    implements EndpointSaveRejectedCopyWith<$R, EndpointSaveRejected, $Out> {
  _EndpointSaveRejectedCopyWithImpl(super.value, super.then, super.then2);

  @override
  late final ClassMapperBase<EndpointSaveRejected> $mapper =
      EndpointSaveRejectedMapper.ensureInitialized();
  @override
  $R call({String? message}) =>
      $apply(FieldCopyWithData({if (message != null) #message: message}));
  @override
  EndpointSaveRejected $make(CopyWithData data) =>
      EndpointSaveRejected(data.get(#message, or: $value.message));

  @override
  EndpointSaveRejectedCopyWith<$R2, EndpointSaveRejected, $Out2>
  $chain<$R2, $Out2>(Then<$Out2, $R2> t) =>
      _EndpointSaveRejectedCopyWithImpl<$R2, $Out2>($value, $cast, t);
}

class EndpointSaveMissingMapper extends ClassMapperBase<EndpointSaveMissing> {
  EndpointSaveMissingMapper._();

  static EndpointSaveMissingMapper? _instance;
  static EndpointSaveMissingMapper ensureInitialized() {
    if (_instance == null) {
      MapperContainer.globals.use(_instance = EndpointSaveMissingMapper._());
    }
    return _instance!;
  }

  @override
  final String id = 'EndpointSaveMissing';

  @override
  final MappableFields<EndpointSaveMissing> fields = const {};

  static EndpointSaveMissing _instantiate(DecodingData data) {
    return EndpointSaveMissing();
  }

  @override
  final Function instantiate = _instantiate;

  static EndpointSaveMissing fromMap(Map<String, dynamic> map) {
    return ensureInitialized().decodeMap<EndpointSaveMissing>(map);
  }

  static EndpointSaveMissing fromJson(String json) {
    return ensureInitialized().decodeJson<EndpointSaveMissing>(json);
  }
}

mixin EndpointSaveMissingMappable {
  String toJson() {
    return EndpointSaveMissingMapper.ensureInitialized()
        .encodeJson<EndpointSaveMissing>(this as EndpointSaveMissing);
  }

  Map<String, dynamic> toMap() {
    return EndpointSaveMissingMapper.ensureInitialized()
        .encodeMap<EndpointSaveMissing>(this as EndpointSaveMissing);
  }

  EndpointSaveMissingCopyWith<
    EndpointSaveMissing,
    EndpointSaveMissing,
    EndpointSaveMissing
  >
  get copyWith =>
      _EndpointSaveMissingCopyWithImpl<
        EndpointSaveMissing,
        EndpointSaveMissing
      >(this as EndpointSaveMissing, $identity, $identity);
  @override
  String toString() {
    return EndpointSaveMissingMapper.ensureInitialized().stringifyValue(
      this as EndpointSaveMissing,
    );
  }

  @override
  bool operator ==(Object other) {
    return EndpointSaveMissingMapper.ensureInitialized().equalsValue(
      this as EndpointSaveMissing,
      other,
    );
  }

  @override
  int get hashCode {
    return EndpointSaveMissingMapper.ensureInitialized().hashValue(
      this as EndpointSaveMissing,
    );
  }
}

extension EndpointSaveMissingValueCopy<$R, $Out>
    on ObjectCopyWith<$R, EndpointSaveMissing, $Out> {
  EndpointSaveMissingCopyWith<$R, EndpointSaveMissing, $Out>
  get $asEndpointSaveMissing => $base.as(
    (v, t, t2) => _EndpointSaveMissingCopyWithImpl<$R, $Out>(v, t, t2),
  );
}

abstract class EndpointSaveMissingCopyWith<
  $R,
  $In extends EndpointSaveMissing,
  $Out
>
    implements ClassCopyWith<$R, $In, $Out> {
  $R call();
  EndpointSaveMissingCopyWith<$R2, $In, $Out2> $chain<$R2, $Out2>(
    Then<$Out2, $R2> t,
  );
}

class _EndpointSaveMissingCopyWithImpl<$R, $Out>
    extends ClassCopyWithBase<$R, EndpointSaveMissing, $Out>
    implements EndpointSaveMissingCopyWith<$R, EndpointSaveMissing, $Out> {
  _EndpointSaveMissingCopyWithImpl(super.value, super.then, super.then2);

  @override
  late final ClassMapperBase<EndpointSaveMissing> $mapper =
      EndpointSaveMissingMapper.ensureInitialized();
  @override
  $R call() => $apply(FieldCopyWithData({}));
  @override
  EndpointSaveMissing $make(CopyWithData data) => EndpointSaveMissing();

  @override
  EndpointSaveMissingCopyWith<$R2, EndpointSaveMissing, $Out2>
  $chain<$R2, $Out2>(Then<$Out2, $R2> t) =>
      _EndpointSaveMissingCopyWithImpl<$R2, $Out2>($value, $cast, t);
}

class EndpointDeletedMapper extends ClassMapperBase<EndpointDeleted> {
  EndpointDeletedMapper._();

  static EndpointDeletedMapper? _instance;
  static EndpointDeletedMapper ensureInitialized() {
    if (_instance == null) {
      MapperContainer.globals.use(_instance = EndpointDeletedMapper._());
    }
    return _instance!;
  }

  @override
  final String id = 'EndpointDeleted';

  static bool _$selectedModelWasRemoved(EndpointDeleted v) =>
      v.selectedModelWasRemoved;
  static const Field<EndpointDeleted, bool> _f$selectedModelWasRemoved = Field(
    'selectedModelWasRemoved',
    _$selectedModelWasRemoved,
  );

  @override
  final MappableFields<EndpointDeleted> fields = const {
    #selectedModelWasRemoved: _f$selectedModelWasRemoved,
  };

  static EndpointDeleted _instantiate(DecodingData data) {
    return EndpointDeleted(
      selectedModelWasRemoved: data.dec(_f$selectedModelWasRemoved),
    );
  }

  @override
  final Function instantiate = _instantiate;

  static EndpointDeleted fromMap(Map<String, dynamic> map) {
    return ensureInitialized().decodeMap<EndpointDeleted>(map);
  }

  static EndpointDeleted fromJson(String json) {
    return ensureInitialized().decodeJson<EndpointDeleted>(json);
  }
}

mixin EndpointDeletedMappable {
  String toJson() {
    return EndpointDeletedMapper.ensureInitialized()
        .encodeJson<EndpointDeleted>(this as EndpointDeleted);
  }

  Map<String, dynamic> toMap() {
    return EndpointDeletedMapper.ensureInitialized().encodeMap<EndpointDeleted>(
      this as EndpointDeleted,
    );
  }

  EndpointDeletedCopyWith<EndpointDeleted, EndpointDeleted, EndpointDeleted>
  get copyWith =>
      _EndpointDeletedCopyWithImpl<EndpointDeleted, EndpointDeleted>(
        this as EndpointDeleted,
        $identity,
        $identity,
      );
  @override
  String toString() {
    return EndpointDeletedMapper.ensureInitialized().stringifyValue(
      this as EndpointDeleted,
    );
  }

  @override
  bool operator ==(Object other) {
    return EndpointDeletedMapper.ensureInitialized().equalsValue(
      this as EndpointDeleted,
      other,
    );
  }

  @override
  int get hashCode {
    return EndpointDeletedMapper.ensureInitialized().hashValue(
      this as EndpointDeleted,
    );
  }
}

extension EndpointDeletedValueCopy<$R, $Out>
    on ObjectCopyWith<$R, EndpointDeleted, $Out> {
  EndpointDeletedCopyWith<$R, EndpointDeleted, $Out> get $asEndpointDeleted =>
      $base.as((v, t, t2) => _EndpointDeletedCopyWithImpl<$R, $Out>(v, t, t2));
}

abstract class EndpointDeletedCopyWith<$R, $In extends EndpointDeleted, $Out>
    implements ClassCopyWith<$R, $In, $Out> {
  $R call({bool? selectedModelWasRemoved});
  EndpointDeletedCopyWith<$R2, $In, $Out2> $chain<$R2, $Out2>(
    Then<$Out2, $R2> t,
  );
}

class _EndpointDeletedCopyWithImpl<$R, $Out>
    extends ClassCopyWithBase<$R, EndpointDeleted, $Out>
    implements EndpointDeletedCopyWith<$R, EndpointDeleted, $Out> {
  _EndpointDeletedCopyWithImpl(super.value, super.then, super.then2);

  @override
  late final ClassMapperBase<EndpointDeleted> $mapper =
      EndpointDeletedMapper.ensureInitialized();
  @override
  $R call({bool? selectedModelWasRemoved}) => $apply(
    FieldCopyWithData({
      if (selectedModelWasRemoved != null)
        #selectedModelWasRemoved: selectedModelWasRemoved,
    }),
  );
  @override
  EndpointDeleted $make(CopyWithData data) => EndpointDeleted(
    selectedModelWasRemoved: data.get(
      #selectedModelWasRemoved,
      or: $value.selectedModelWasRemoved,
    ),
  );

  @override
  EndpointDeletedCopyWith<$R2, EndpointDeleted, $Out2> $chain<$R2, $Out2>(
    Then<$Out2, $R2> t,
  ) => _EndpointDeletedCopyWithImpl<$R2, $Out2>($value, $cast, t);
}

class EndpointDeleteMissingMapper
    extends ClassMapperBase<EndpointDeleteMissing> {
  EndpointDeleteMissingMapper._();

  static EndpointDeleteMissingMapper? _instance;
  static EndpointDeleteMissingMapper ensureInitialized() {
    if (_instance == null) {
      MapperContainer.globals.use(_instance = EndpointDeleteMissingMapper._());
    }
    return _instance!;
  }

  @override
  final String id = 'EndpointDeleteMissing';

  @override
  final MappableFields<EndpointDeleteMissing> fields = const {};

  static EndpointDeleteMissing _instantiate(DecodingData data) {
    return EndpointDeleteMissing();
  }

  @override
  final Function instantiate = _instantiate;

  static EndpointDeleteMissing fromMap(Map<String, dynamic> map) {
    return ensureInitialized().decodeMap<EndpointDeleteMissing>(map);
  }

  static EndpointDeleteMissing fromJson(String json) {
    return ensureInitialized().decodeJson<EndpointDeleteMissing>(json);
  }
}

mixin EndpointDeleteMissingMappable {
  String toJson() {
    return EndpointDeleteMissingMapper.ensureInitialized()
        .encodeJson<EndpointDeleteMissing>(this as EndpointDeleteMissing);
  }

  Map<String, dynamic> toMap() {
    return EndpointDeleteMissingMapper.ensureInitialized()
        .encodeMap<EndpointDeleteMissing>(this as EndpointDeleteMissing);
  }

  EndpointDeleteMissingCopyWith<
    EndpointDeleteMissing,
    EndpointDeleteMissing,
    EndpointDeleteMissing
  >
  get copyWith =>
      _EndpointDeleteMissingCopyWithImpl<
        EndpointDeleteMissing,
        EndpointDeleteMissing
      >(this as EndpointDeleteMissing, $identity, $identity);
  @override
  String toString() {
    return EndpointDeleteMissingMapper.ensureInitialized().stringifyValue(
      this as EndpointDeleteMissing,
    );
  }

  @override
  bool operator ==(Object other) {
    return EndpointDeleteMissingMapper.ensureInitialized().equalsValue(
      this as EndpointDeleteMissing,
      other,
    );
  }

  @override
  int get hashCode {
    return EndpointDeleteMissingMapper.ensureInitialized().hashValue(
      this as EndpointDeleteMissing,
    );
  }
}

extension EndpointDeleteMissingValueCopy<$R, $Out>
    on ObjectCopyWith<$R, EndpointDeleteMissing, $Out> {
  EndpointDeleteMissingCopyWith<$R, EndpointDeleteMissing, $Out>
  get $asEndpointDeleteMissing => $base.as(
    (v, t, t2) => _EndpointDeleteMissingCopyWithImpl<$R, $Out>(v, t, t2),
  );
}

abstract class EndpointDeleteMissingCopyWith<
  $R,
  $In extends EndpointDeleteMissing,
  $Out
>
    implements ClassCopyWith<$R, $In, $Out> {
  $R call();
  EndpointDeleteMissingCopyWith<$R2, $In, $Out2> $chain<$R2, $Out2>(
    Then<$Out2, $R2> t,
  );
}

class _EndpointDeleteMissingCopyWithImpl<$R, $Out>
    extends ClassCopyWithBase<$R, EndpointDeleteMissing, $Out>
    implements EndpointDeleteMissingCopyWith<$R, EndpointDeleteMissing, $Out> {
  _EndpointDeleteMissingCopyWithImpl(super.value, super.then, super.then2);

  @override
  late final ClassMapperBase<EndpointDeleteMissing> $mapper =
      EndpointDeleteMissingMapper.ensureInitialized();
  @override
  $R call() => $apply(FieldCopyWithData({}));
  @override
  EndpointDeleteMissing $make(CopyWithData data) => EndpointDeleteMissing();

  @override
  EndpointDeleteMissingCopyWith<$R2, EndpointDeleteMissing, $Out2>
  $chain<$R2, $Out2>(Then<$Out2, $R2> t) =>
      _EndpointDeleteMissingCopyWithImpl<$R2, $Out2>($value, $cast, t);
}

