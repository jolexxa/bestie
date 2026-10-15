// coverage:ignore-file
// GENERATED CODE - DO NOT MODIFY BY HAND
// dart format off
// ignore_for_file: type=lint
// ignore_for_file: invalid_use_of_protected_member
// ignore_for_file: unused_element, unnecessary_cast, override_on_non_overriding_member
// ignore_for_file: strict_raw_type, inference_failure_on_untyped_parameter

part of 'exit_status.dart';

class ExitStatusMapper extends ClassMapperBase<ExitStatus> {
  ExitStatusMapper._();

  static ExitStatusMapper? _instance;
  static ExitStatusMapper ensureInitialized() {
    if (_instance == null) {
      MapperContainer.globals.use(_instance = ExitStatusMapper._());
      ExitedWithCodeMapper.ensureInitialized();
      KilledBySignalMapper.ensureInitialized();
      ExitUnreportedMapper.ensureInitialized();
    }
    return _instance!;
  }

  @override
  final String id = 'ExitStatus';

  @override
  final MappableFields<ExitStatus> fields = const {};

  static ExitStatus _instantiate(DecodingData data) {
    throw MapperException.missingSubclass(
      'ExitStatus',
      'kind',
      '${data.value['kind']}',
    );
  }

  @override
  final Function instantiate = _instantiate;

  static ExitStatus fromMap(Map<String, dynamic> map) {
    return ensureInitialized().decodeMap<ExitStatus>(map);
  }

  static ExitStatus fromJson(String json) {
    return ensureInitialized().decodeJson<ExitStatus>(json);
  }
}

mixin ExitStatusMappable {
  String toJson();
  Map<String, dynamic> toMap();
  ExitStatusCopyWith<ExitStatus, ExitStatus, ExitStatus> get copyWith;
}

abstract class ExitStatusCopyWith<$R, $In extends ExitStatus, $Out>
    implements ClassCopyWith<$R, $In, $Out> {
  $R call();
  ExitStatusCopyWith<$R2, $In, $Out2> $chain<$R2, $Out2>(Then<$Out2, $R2> t);
}

class ExitedWithCodeMapper extends SubClassMapperBase<ExitedWithCode> {
  ExitedWithCodeMapper._();

  static ExitedWithCodeMapper? _instance;
  static ExitedWithCodeMapper ensureInitialized() {
    if (_instance == null) {
      MapperContainer.globals.use(_instance = ExitedWithCodeMapper._());
      ExitStatusMapper.ensureInitialized().addSubMapper(_instance!);
    }
    return _instance!;
  }

  @override
  final String id = 'ExitedWithCode';

  static int _$code(ExitedWithCode v) => v.code;
  static const Field<ExitedWithCode, int> _f$code = Field('code', _$code);

  @override
  final MappableFields<ExitedWithCode> fields = const {#code: _f$code};

  @override
  final String discriminatorKey = 'kind';
  @override
  final dynamic discriminatorValue = 'code';
  @override
  late final ClassMapperBase superMapper = ExitStatusMapper.ensureInitialized();

  static ExitedWithCode _instantiate(DecodingData data) {
    return ExitedWithCode(data.dec(_f$code));
  }

  @override
  final Function instantiate = _instantiate;

  static ExitedWithCode fromMap(Map<String, dynamic> map) {
    return ensureInitialized().decodeMap<ExitedWithCode>(map);
  }

  static ExitedWithCode fromJson(String json) {
    return ensureInitialized().decodeJson<ExitedWithCode>(json);
  }
}

mixin ExitedWithCodeMappable {
  String toJson() {
    return ExitedWithCodeMapper.ensureInitialized().encodeJson<ExitedWithCode>(
      this as ExitedWithCode,
    );
  }

  Map<String, dynamic> toMap() {
    return ExitedWithCodeMapper.ensureInitialized().encodeMap<ExitedWithCode>(
      this as ExitedWithCode,
    );
  }

  ExitedWithCodeCopyWith<ExitedWithCode, ExitedWithCode, ExitedWithCode>
  get copyWith => _ExitedWithCodeCopyWithImpl<ExitedWithCode, ExitedWithCode>(
    this as ExitedWithCode,
    $identity,
    $identity,
  );
  @override
  String toString() {
    return ExitedWithCodeMapper.ensureInitialized().stringifyValue(
      this as ExitedWithCode,
    );
  }

  @override
  bool operator ==(Object other) {
    return ExitedWithCodeMapper.ensureInitialized().equalsValue(
      this as ExitedWithCode,
      other,
    );
  }

  @override
  int get hashCode {
    return ExitedWithCodeMapper.ensureInitialized().hashValue(
      this as ExitedWithCode,
    );
  }
}

extension ExitedWithCodeValueCopy<$R, $Out>
    on ObjectCopyWith<$R, ExitedWithCode, $Out> {
  ExitedWithCodeCopyWith<$R, ExitedWithCode, $Out> get $asExitedWithCode =>
      $base.as((v, t, t2) => _ExitedWithCodeCopyWithImpl<$R, $Out>(v, t, t2));
}

abstract class ExitedWithCodeCopyWith<$R, $In extends ExitedWithCode, $Out>
    implements ExitStatusCopyWith<$R, $In, $Out> {
  @override
  $R call({int? code});
  ExitedWithCodeCopyWith<$R2, $In, $Out2> $chain<$R2, $Out2>(
    Then<$Out2, $R2> t,
  );
}

class _ExitedWithCodeCopyWithImpl<$R, $Out>
    extends ClassCopyWithBase<$R, ExitedWithCode, $Out>
    implements ExitedWithCodeCopyWith<$R, ExitedWithCode, $Out> {
  _ExitedWithCodeCopyWithImpl(super.value, super.then, super.then2);

  @override
  late final ClassMapperBase<ExitedWithCode> $mapper =
      ExitedWithCodeMapper.ensureInitialized();
  @override
  $R call({int? code}) =>
      $apply(FieldCopyWithData({if (code != null) #code: code}));
  @override
  ExitedWithCode $make(CopyWithData data) =>
      ExitedWithCode(data.get(#code, or: $value.code));

  @override
  ExitedWithCodeCopyWith<$R2, ExitedWithCode, $Out2> $chain<$R2, $Out2>(
    Then<$Out2, $R2> t,
  ) => _ExitedWithCodeCopyWithImpl<$R2, $Out2>($value, $cast, t);
}

class KilledBySignalMapper extends SubClassMapperBase<KilledBySignal> {
  KilledBySignalMapper._();

  static KilledBySignalMapper? _instance;
  static KilledBySignalMapper ensureInitialized() {
    if (_instance == null) {
      MapperContainer.globals.use(_instance = KilledBySignalMapper._());
      ExitStatusMapper.ensureInitialized().addSubMapper(_instance!);
    }
    return _instance!;
  }

  @override
  final String id = 'KilledBySignal';

  static int _$signal(KilledBySignal v) => v.signal;
  static const Field<KilledBySignal, int> _f$signal = Field('signal', _$signal);

  @override
  final MappableFields<KilledBySignal> fields = const {#signal: _f$signal};

  @override
  final String discriminatorKey = 'kind';
  @override
  final dynamic discriminatorValue = 'signal';
  @override
  late final ClassMapperBase superMapper = ExitStatusMapper.ensureInitialized();

  static KilledBySignal _instantiate(DecodingData data) {
    return KilledBySignal(data.dec(_f$signal));
  }

  @override
  final Function instantiate = _instantiate;

  static KilledBySignal fromMap(Map<String, dynamic> map) {
    return ensureInitialized().decodeMap<KilledBySignal>(map);
  }

  static KilledBySignal fromJson(String json) {
    return ensureInitialized().decodeJson<KilledBySignal>(json);
  }
}

mixin KilledBySignalMappable {
  String toJson() {
    return KilledBySignalMapper.ensureInitialized().encodeJson<KilledBySignal>(
      this as KilledBySignal,
    );
  }

  Map<String, dynamic> toMap() {
    return KilledBySignalMapper.ensureInitialized().encodeMap<KilledBySignal>(
      this as KilledBySignal,
    );
  }

  KilledBySignalCopyWith<KilledBySignal, KilledBySignal, KilledBySignal>
  get copyWith => _KilledBySignalCopyWithImpl<KilledBySignal, KilledBySignal>(
    this as KilledBySignal,
    $identity,
    $identity,
  );
  @override
  String toString() {
    return KilledBySignalMapper.ensureInitialized().stringifyValue(
      this as KilledBySignal,
    );
  }

  @override
  bool operator ==(Object other) {
    return KilledBySignalMapper.ensureInitialized().equalsValue(
      this as KilledBySignal,
      other,
    );
  }

  @override
  int get hashCode {
    return KilledBySignalMapper.ensureInitialized().hashValue(
      this as KilledBySignal,
    );
  }
}

extension KilledBySignalValueCopy<$R, $Out>
    on ObjectCopyWith<$R, KilledBySignal, $Out> {
  KilledBySignalCopyWith<$R, KilledBySignal, $Out> get $asKilledBySignal =>
      $base.as((v, t, t2) => _KilledBySignalCopyWithImpl<$R, $Out>(v, t, t2));
}

abstract class KilledBySignalCopyWith<$R, $In extends KilledBySignal, $Out>
    implements ExitStatusCopyWith<$R, $In, $Out> {
  @override
  $R call({int? signal});
  KilledBySignalCopyWith<$R2, $In, $Out2> $chain<$R2, $Out2>(
    Then<$Out2, $R2> t,
  );
}

class _KilledBySignalCopyWithImpl<$R, $Out>
    extends ClassCopyWithBase<$R, KilledBySignal, $Out>
    implements KilledBySignalCopyWith<$R, KilledBySignal, $Out> {
  _KilledBySignalCopyWithImpl(super.value, super.then, super.then2);

  @override
  late final ClassMapperBase<KilledBySignal> $mapper =
      KilledBySignalMapper.ensureInitialized();
  @override
  $R call({int? signal}) =>
      $apply(FieldCopyWithData({if (signal != null) #signal: signal}));
  @override
  KilledBySignal $make(CopyWithData data) =>
      KilledBySignal(data.get(#signal, or: $value.signal));

  @override
  KilledBySignalCopyWith<$R2, KilledBySignal, $Out2> $chain<$R2, $Out2>(
    Then<$Out2, $R2> t,
  ) => _KilledBySignalCopyWithImpl<$R2, $Out2>($value, $cast, t);
}

class ExitUnreportedMapper extends SubClassMapperBase<ExitUnreported> {
  ExitUnreportedMapper._();

  static ExitUnreportedMapper? _instance;
  static ExitUnreportedMapper ensureInitialized() {
    if (_instance == null) {
      MapperContainer.globals.use(_instance = ExitUnreportedMapper._());
      ExitStatusMapper.ensureInitialized().addSubMapper(_instance!);
    }
    return _instance!;
  }

  @override
  final String id = 'ExitUnreported';

  @override
  final MappableFields<ExitUnreported> fields = const {};

  @override
  final String discriminatorKey = 'kind';
  @override
  final dynamic discriminatorValue = 'unreported';
  @override
  late final ClassMapperBase superMapper = ExitStatusMapper.ensureInitialized();

  static ExitUnreported _instantiate(DecodingData data) {
    return ExitUnreported();
  }

  @override
  final Function instantiate = _instantiate;

  static ExitUnreported fromMap(Map<String, dynamic> map) {
    return ensureInitialized().decodeMap<ExitUnreported>(map);
  }

  static ExitUnreported fromJson(String json) {
    return ensureInitialized().decodeJson<ExitUnreported>(json);
  }
}

mixin ExitUnreportedMappable {
  String toJson() {
    return ExitUnreportedMapper.ensureInitialized().encodeJson<ExitUnreported>(
      this as ExitUnreported,
    );
  }

  Map<String, dynamic> toMap() {
    return ExitUnreportedMapper.ensureInitialized().encodeMap<ExitUnreported>(
      this as ExitUnreported,
    );
  }

  ExitUnreportedCopyWith<ExitUnreported, ExitUnreported, ExitUnreported>
  get copyWith => _ExitUnreportedCopyWithImpl<ExitUnreported, ExitUnreported>(
    this as ExitUnreported,
    $identity,
    $identity,
  );
  @override
  String toString() {
    return ExitUnreportedMapper.ensureInitialized().stringifyValue(
      this as ExitUnreported,
    );
  }

  @override
  bool operator ==(Object other) {
    return ExitUnreportedMapper.ensureInitialized().equalsValue(
      this as ExitUnreported,
      other,
    );
  }

  @override
  int get hashCode {
    return ExitUnreportedMapper.ensureInitialized().hashValue(
      this as ExitUnreported,
    );
  }
}

extension ExitUnreportedValueCopy<$R, $Out>
    on ObjectCopyWith<$R, ExitUnreported, $Out> {
  ExitUnreportedCopyWith<$R, ExitUnreported, $Out> get $asExitUnreported =>
      $base.as((v, t, t2) => _ExitUnreportedCopyWithImpl<$R, $Out>(v, t, t2));
}

abstract class ExitUnreportedCopyWith<$R, $In extends ExitUnreported, $Out>
    implements ExitStatusCopyWith<$R, $In, $Out> {
  @override
  $R call();
  ExitUnreportedCopyWith<$R2, $In, $Out2> $chain<$R2, $Out2>(
    Then<$Out2, $R2> t,
  );
}

class _ExitUnreportedCopyWithImpl<$R, $Out>
    extends ClassCopyWithBase<$R, ExitUnreported, $Out>
    implements ExitUnreportedCopyWith<$R, ExitUnreported, $Out> {
  _ExitUnreportedCopyWithImpl(super.value, super.then, super.then2);

  @override
  late final ClassMapperBase<ExitUnreported> $mapper =
      ExitUnreportedMapper.ensureInitialized();
  @override
  $R call() => $apply(FieldCopyWithData({}));
  @override
  ExitUnreported $make(CopyWithData data) => ExitUnreported();

  @override
  ExitUnreportedCopyWith<$R2, ExitUnreported, $Out2> $chain<$R2, $Out2>(
    Then<$Out2, $R2> t,
  ) => _ExitUnreportedCopyWithImpl<$R2, $Out2>($value, $cast, t);
}

