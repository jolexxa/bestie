// coverage:ignore-file
// GENERATED CODE - DO NOT MODIFY BY HAND
// dart format off
// ignore_for_file: type=lint
// ignore_for_file: invalid_use_of_protected_member
// ignore_for_file: unused_element, unnecessary_cast, override_on_non_overriding_member
// ignore_for_file: strict_raw_type, inference_failure_on_untyped_parameter

part of 'status_bar.dart';

class ModelReadingMapper extends ClassMapperBase<ModelReading> {
  ModelReadingMapper._();

  static ModelReadingMapper? _instance;
  static ModelReadingMapper ensureInitialized() {
    if (_instance == null) {
      MapperContainer.globals.use(_instance = ModelReadingMapper._());
    }
    return _instance!;
  }

  @override
  final String id = 'ModelReading';

  static String _$model(ModelReading v) => v.model;
  static const Field<ModelReading, String> _f$model = Field('model', _$model);
  static String? _$effortLevel(ModelReading v) => v.effortLevel;
  static const Field<ModelReading, String> _f$effortLevel = Field(
    'effortLevel',
    _$effortLevel,
    opt: true,
  );
  static String? _$effortKey(ModelReading v) => v.effortKey;
  static const Field<ModelReading, String> _f$effortKey = Field(
    'effortKey',
    _$effortKey,
    opt: true,
  );

  @override
  final MappableFields<ModelReading> fields = const {
    #model: _f$model,
    #effortLevel: _f$effortLevel,
    #effortKey: _f$effortKey,
  };

  static ModelReading _instantiate(DecodingData data) {
    return ModelReading(
      model: data.dec(_f$model),
      effortLevel: data.dec(_f$effortLevel),
      effortKey: data.dec(_f$effortKey),
    );
  }

  @override
  final Function instantiate = _instantiate;

  static ModelReading fromMap(Map<String, dynamic> map) {
    return ensureInitialized().decodeMap<ModelReading>(map);
  }

  static ModelReading fromJson(String json) {
    return ensureInitialized().decodeJson<ModelReading>(json);
  }
}

mixin ModelReadingMappable {
  String toJson() {
    return ModelReadingMapper.ensureInitialized().encodeJson<ModelReading>(
      this as ModelReading,
    );
  }

  Map<String, dynamic> toMap() {
    return ModelReadingMapper.ensureInitialized().encodeMap<ModelReading>(
      this as ModelReading,
    );
  }

  ModelReadingCopyWith<ModelReading, ModelReading, ModelReading> get copyWith =>
      _ModelReadingCopyWithImpl<ModelReading, ModelReading>(
        this as ModelReading,
        $identity,
        $identity,
      );
  @override
  String toString() {
    return ModelReadingMapper.ensureInitialized().stringifyValue(
      this as ModelReading,
    );
  }

  @override
  bool operator ==(Object other) {
    return ModelReadingMapper.ensureInitialized().equalsValue(
      this as ModelReading,
      other,
    );
  }

  @override
  int get hashCode {
    return ModelReadingMapper.ensureInitialized().hashValue(
      this as ModelReading,
    );
  }
}

extension ModelReadingValueCopy<$R, $Out>
    on ObjectCopyWith<$R, ModelReading, $Out> {
  ModelReadingCopyWith<$R, ModelReading, $Out> get $asModelReading =>
      $base.as((v, t, t2) => _ModelReadingCopyWithImpl<$R, $Out>(v, t, t2));
}

abstract class ModelReadingCopyWith<$R, $In extends ModelReading, $Out>
    implements ClassCopyWith<$R, $In, $Out> {
  $R call({String? model, String? effortLevel, String? effortKey});
  ModelReadingCopyWith<$R2, $In, $Out2> $chain<$R2, $Out2>(Then<$Out2, $R2> t);
}

class _ModelReadingCopyWithImpl<$R, $Out>
    extends ClassCopyWithBase<$R, ModelReading, $Out>
    implements ModelReadingCopyWith<$R, ModelReading, $Out> {
  _ModelReadingCopyWithImpl(super.value, super.then, super.then2);

  @override
  late final ClassMapperBase<ModelReading> $mapper =
      ModelReadingMapper.ensureInitialized();
  @override
  $R call({
    String? model,
    Object? effortLevel = $none,
    Object? effortKey = $none,
  }) => $apply(
    FieldCopyWithData({
      if (model != null) #model: model,
      if (effortLevel != $none) #effortLevel: effortLevel,
      if (effortKey != $none) #effortKey: effortKey,
    }),
  );
  @override
  ModelReading $make(CopyWithData data) => ModelReading(
    model: data.get(#model, or: $value.model),
    effortLevel: data.get(#effortLevel, or: $value.effortLevel),
    effortKey: data.get(#effortKey, or: $value.effortKey),
  );

  @override
  ModelReadingCopyWith<$R2, ModelReading, $Out2> $chain<$R2, $Out2>(
    Then<$Out2, $R2> t,
  ) => _ModelReadingCopyWithImpl<$R2, $Out2>($value, $cast, t);
}

class HintReadingMapper extends ClassMapperBase<HintReading> {
  HintReadingMapper._();

  static HintReadingMapper? _instance;
  static HintReadingMapper ensureInitialized() {
    if (_instance == null) {
      MapperContainer.globals.use(_instance = HintReadingMapper._());
      KeyHintMapper.ensureInitialized();
    }
    return _instance!;
  }

  @override
  final String id = 'HintReading';

  static List<KeyHint> _$hints(HintReading v) => v.hints;
  static const Field<HintReading, List<KeyHint>> _f$hints = Field(
    'hints',
    _$hints,
  );

  @override
  final MappableFields<HintReading> fields = const {#hints: _f$hints};

  static HintReading _instantiate(DecodingData data) {
    return HintReading(data.dec(_f$hints));
  }

  @override
  final Function instantiate = _instantiate;

  static HintReading fromMap(Map<String, dynamic> map) {
    return ensureInitialized().decodeMap<HintReading>(map);
  }

  static HintReading fromJson(String json) {
    return ensureInitialized().decodeJson<HintReading>(json);
  }
}

mixin HintReadingMappable {
  String toJson() {
    return HintReadingMapper.ensureInitialized().encodeJson<HintReading>(
      this as HintReading,
    );
  }

  Map<String, dynamic> toMap() {
    return HintReadingMapper.ensureInitialized().encodeMap<HintReading>(
      this as HintReading,
    );
  }

  HintReadingCopyWith<HintReading, HintReading, HintReading> get copyWith =>
      _HintReadingCopyWithImpl<HintReading, HintReading>(
        this as HintReading,
        $identity,
        $identity,
      );
  @override
  String toString() {
    return HintReadingMapper.ensureInitialized().stringifyValue(
      this as HintReading,
    );
  }

  @override
  bool operator ==(Object other) {
    return HintReadingMapper.ensureInitialized().equalsValue(
      this as HintReading,
      other,
    );
  }

  @override
  int get hashCode {
    return HintReadingMapper.ensureInitialized().hashValue(this as HintReading);
  }
}

extension HintReadingValueCopy<$R, $Out>
    on ObjectCopyWith<$R, HintReading, $Out> {
  HintReadingCopyWith<$R, HintReading, $Out> get $asHintReading =>
      $base.as((v, t, t2) => _HintReadingCopyWithImpl<$R, $Out>(v, t, t2));
}

abstract class HintReadingCopyWith<$R, $In extends HintReading, $Out>
    implements ClassCopyWith<$R, $In, $Out> {
  ListCopyWith<$R, KeyHint, KeyHintCopyWith<$R, KeyHint, KeyHint>> get hints;
  $R call({List<KeyHint>? hints});
  HintReadingCopyWith<$R2, $In, $Out2> $chain<$R2, $Out2>(Then<$Out2, $R2> t);
}

class _HintReadingCopyWithImpl<$R, $Out>
    extends ClassCopyWithBase<$R, HintReading, $Out>
    implements HintReadingCopyWith<$R, HintReading, $Out> {
  _HintReadingCopyWithImpl(super.value, super.then, super.then2);

  @override
  late final ClassMapperBase<HintReading> $mapper =
      HintReadingMapper.ensureInitialized();
  @override
  ListCopyWith<$R, KeyHint, KeyHintCopyWith<$R, KeyHint, KeyHint>> get hints =>
      ListCopyWith(
        $value.hints,
        (v, t) => v.copyWith.$chain(t),
        (v) => call(hints: v),
      );
  @override
  $R call({List<KeyHint>? hints}) =>
      $apply(FieldCopyWithData({if (hints != null) #hints: hints}));
  @override
  HintReading $make(CopyWithData data) =>
      HintReading(data.get(#hints, or: $value.hints));

  @override
  HintReadingCopyWith<$R2, HintReading, $Out2> $chain<$R2, $Out2>(
    Then<$Out2, $R2> t,
  ) => _HintReadingCopyWithImpl<$R2, $Out2>($value, $cast, t);
}

