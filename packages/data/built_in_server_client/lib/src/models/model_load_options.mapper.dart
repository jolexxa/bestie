// coverage:ignore-file
// GENERATED CODE - DO NOT MODIFY BY HAND
// dart format off
// ignore_for_file: type=lint
// ignore_for_file: invalid_use_of_protected_member
// ignore_for_file: unused_element, unnecessary_cast, override_on_non_overriding_member
// ignore_for_file: strict_raw_type, inference_failure_on_untyped_parameter

part of 'model_load_options.dart';

class ModelLoadOptionsMapper extends ClassMapperBase<ModelLoadOptions> {
  ModelLoadOptionsMapper._();

  static ModelLoadOptionsMapper? _instance;
  static ModelLoadOptionsMapper ensureInitialized() {
    if (_instance == null) {
      MapperContainer.globals.use(_instance = ModelLoadOptionsMapper._());
      KvCacheTypeMapper.ensureInitialized();
    }
    return _instance!;
  }

  @override
  final String id = 'ModelLoadOptions';

  static KvCacheType _$kvCacheType(ModelLoadOptions v) => v.kvCacheType;
  static const Field<ModelLoadOptions, KvCacheType> _f$kvCacheType = Field(
    'kvCacheType',
    _$kvCacheType,
  );
  static int? _$contextCap(ModelLoadOptions v) => v.contextCap;
  static const Field<ModelLoadOptions, int> _f$contextCap = Field(
    'contextCap',
    _$contextCap,
    opt: true,
  );

  @override
  final MappableFields<ModelLoadOptions> fields = const {
    #kvCacheType: _f$kvCacheType,
    #contextCap: _f$contextCap,
  };

  static ModelLoadOptions _instantiate(DecodingData data) {
    return ModelLoadOptions(
      kvCacheType: data.dec(_f$kvCacheType),
      contextCap: data.dec(_f$contextCap),
    );
  }

  @override
  final Function instantiate = _instantiate;

  static ModelLoadOptions fromMap(Map<String, dynamic> map) {
    return ensureInitialized().decodeMap<ModelLoadOptions>(map);
  }

  static ModelLoadOptions fromJson(String json) {
    return ensureInitialized().decodeJson<ModelLoadOptions>(json);
  }
}

mixin ModelLoadOptionsMappable {
  String toJson() {
    return ModelLoadOptionsMapper.ensureInitialized()
        .encodeJson<ModelLoadOptions>(this as ModelLoadOptions);
  }

  Map<String, dynamic> toMap() {
    return ModelLoadOptionsMapper.ensureInitialized()
        .encodeMap<ModelLoadOptions>(this as ModelLoadOptions);
  }

  ModelLoadOptionsCopyWith<ModelLoadOptions, ModelLoadOptions, ModelLoadOptions>
  get copyWith =>
      _ModelLoadOptionsCopyWithImpl<ModelLoadOptions, ModelLoadOptions>(
        this as ModelLoadOptions,
        $identity,
        $identity,
      );
  @override
  String toString() {
    return ModelLoadOptionsMapper.ensureInitialized().stringifyValue(
      this as ModelLoadOptions,
    );
  }

  @override
  bool operator ==(Object other) {
    return ModelLoadOptionsMapper.ensureInitialized().equalsValue(
      this as ModelLoadOptions,
      other,
    );
  }

  @override
  int get hashCode {
    return ModelLoadOptionsMapper.ensureInitialized().hashValue(
      this as ModelLoadOptions,
    );
  }
}

extension ModelLoadOptionsValueCopy<$R, $Out>
    on ObjectCopyWith<$R, ModelLoadOptions, $Out> {
  ModelLoadOptionsCopyWith<$R, ModelLoadOptions, $Out>
  get $asModelLoadOptions =>
      $base.as((v, t, t2) => _ModelLoadOptionsCopyWithImpl<$R, $Out>(v, t, t2));
}

abstract class ModelLoadOptionsCopyWith<$R, $In extends ModelLoadOptions, $Out>
    implements ClassCopyWith<$R, $In, $Out> {
  $R call({KvCacheType? kvCacheType, int? contextCap});
  ModelLoadOptionsCopyWith<$R2, $In, $Out2> $chain<$R2, $Out2>(
    Then<$Out2, $R2> t,
  );
}

class _ModelLoadOptionsCopyWithImpl<$R, $Out>
    extends ClassCopyWithBase<$R, ModelLoadOptions, $Out>
    implements ModelLoadOptionsCopyWith<$R, ModelLoadOptions, $Out> {
  _ModelLoadOptionsCopyWithImpl(super.value, super.then, super.then2);

  @override
  late final ClassMapperBase<ModelLoadOptions> $mapper =
      ModelLoadOptionsMapper.ensureInitialized();
  @override
  $R call({KvCacheType? kvCacheType, Object? contextCap = $none}) => $apply(
    FieldCopyWithData({
      if (kvCacheType != null) #kvCacheType: kvCacheType,
      if (contextCap != $none) #contextCap: contextCap,
    }),
  );
  @override
  ModelLoadOptions $make(CopyWithData data) => ModelLoadOptions(
    kvCacheType: data.get(#kvCacheType, or: $value.kvCacheType),
    contextCap: data.get(#contextCap, or: $value.contextCap),
  );

  @override
  ModelLoadOptionsCopyWith<$R2, ModelLoadOptions, $Out2> $chain<$R2, $Out2>(
    Then<$Out2, $R2> t,
  ) => _ModelLoadOptionsCopyWithImpl<$R2, $Out2>($value, $cast, t);
}

