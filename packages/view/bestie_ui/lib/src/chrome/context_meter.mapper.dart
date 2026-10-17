// coverage:ignore-file
// GENERATED CODE - DO NOT MODIFY BY HAND
// dart format off
// ignore_for_file: type=lint
// ignore_for_file: invalid_use_of_protected_member
// ignore_for_file: unused_element, unnecessary_cast, override_on_non_overriding_member
// ignore_for_file: strict_raw_type, inference_failure_on_untyped_parameter

part of 'context_meter.dart';

class ContextReadingMapper extends ClassMapperBase<ContextReading> {
  ContextReadingMapper._();

  static ContextReadingMapper? _instance;
  static ContextReadingMapper ensureInitialized() {
    if (_instance == null) {
      MapperContainer.globals.use(_instance = ContextReadingMapper._());
    }
    return _instance!;
  }

  @override
  final String id = 'ContextReading';

  static int _$used(ContextReading v) => v.used;
  static const Field<ContextReading, int> _f$used = Field('used', _$used);
  static int _$total(ContextReading v) => v.total;
  static const Field<ContextReading, int> _f$total = Field('total', _$total);
  static int _$remainingPercent(ContextReading v) => v.remainingPercent;
  static const Field<ContextReading, int> _f$remainingPercent = Field(
    'remainingPercent',
    _$remainingPercent,
  );

  @override
  final MappableFields<ContextReading> fields = const {
    #used: _f$used,
    #total: _f$total,
    #remainingPercent: _f$remainingPercent,
  };

  static ContextReading _instantiate(DecodingData data) {
    return ContextReading(
      used: data.dec(_f$used),
      total: data.dec(_f$total),
      remainingPercent: data.dec(_f$remainingPercent),
    );
  }

  @override
  final Function instantiate = _instantiate;

  static ContextReading fromMap(Map<String, dynamic> map) {
    return ensureInitialized().decodeMap<ContextReading>(map);
  }

  static ContextReading fromJson(String json) {
    return ensureInitialized().decodeJson<ContextReading>(json);
  }
}

mixin ContextReadingMappable {
  String toJson() {
    return ContextReadingMapper.ensureInitialized().encodeJson<ContextReading>(
      this as ContextReading,
    );
  }

  Map<String, dynamic> toMap() {
    return ContextReadingMapper.ensureInitialized().encodeMap<ContextReading>(
      this as ContextReading,
    );
  }

  ContextReadingCopyWith<ContextReading, ContextReading, ContextReading>
  get copyWith => _ContextReadingCopyWithImpl<ContextReading, ContextReading>(
    this as ContextReading,
    $identity,
    $identity,
  );
  @override
  String toString() {
    return ContextReadingMapper.ensureInitialized().stringifyValue(
      this as ContextReading,
    );
  }

  @override
  bool operator ==(Object other) {
    return ContextReadingMapper.ensureInitialized().equalsValue(
      this as ContextReading,
      other,
    );
  }

  @override
  int get hashCode {
    return ContextReadingMapper.ensureInitialized().hashValue(
      this as ContextReading,
    );
  }
}

extension ContextReadingValueCopy<$R, $Out>
    on ObjectCopyWith<$R, ContextReading, $Out> {
  ContextReadingCopyWith<$R, ContextReading, $Out> get $asContextReading =>
      $base.as((v, t, t2) => _ContextReadingCopyWithImpl<$R, $Out>(v, t, t2));
}

abstract class ContextReadingCopyWith<$R, $In extends ContextReading, $Out>
    implements ClassCopyWith<$R, $In, $Out> {
  $R call({int? used, int? total, int? remainingPercent});
  ContextReadingCopyWith<$R2, $In, $Out2> $chain<$R2, $Out2>(
    Then<$Out2, $R2> t,
  );
}

class _ContextReadingCopyWithImpl<$R, $Out>
    extends ClassCopyWithBase<$R, ContextReading, $Out>
    implements ContextReadingCopyWith<$R, ContextReading, $Out> {
  _ContextReadingCopyWithImpl(super.value, super.then, super.then2);

  @override
  late final ClassMapperBase<ContextReading> $mapper =
      ContextReadingMapper.ensureInitialized();
  @override
  $R call({int? used, int? total, int? remainingPercent}) => $apply(
    FieldCopyWithData({
      if (used != null) #used: used,
      if (total != null) #total: total,
      if (remainingPercent != null) #remainingPercent: remainingPercent,
    }),
  );
  @override
  ContextReading $make(CopyWithData data) => ContextReading(
    used: data.get(#used, or: $value.used),
    total: data.get(#total, or: $value.total),
    remainingPercent: data.get(#remainingPercent, or: $value.remainingPercent),
  );

  @override
  ContextReadingCopyWith<$R2, ContextReading, $Out2> $chain<$R2, $Out2>(
    Then<$Out2, $R2> t,
  ) => _ContextReadingCopyWithImpl<$R2, $Out2>($value, $cast, t);
}

