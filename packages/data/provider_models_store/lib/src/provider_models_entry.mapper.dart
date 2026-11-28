// coverage:ignore-file
// GENERATED CODE - DO NOT MODIFY BY HAND
// dart format off
// ignore_for_file: type=lint
// ignore_for_file: invalid_use_of_protected_member
// ignore_for_file: unused_element, unnecessary_cast, override_on_non_overriding_member
// ignore_for_file: strict_raw_type, inference_failure_on_untyped_parameter

part of 'provider_models_entry.dart';

class ProviderModelsEntryMapper extends ClassMapperBase<ProviderModelsEntry> {
  ProviderModelsEntryMapper._();

  static ProviderModelsEntryMapper? _instance;
  static ProviderModelsEntryMapper ensureInitialized() {
    if (_instance == null) {
      MapperContainer.globals.use(_instance = ProviderModelsEntryMapper._());
      ProviderModelInfoMapper.ensureInitialized();
    }
    return _instance!;
  }

  @override
  final String id = 'ProviderModelsEntry';

  static DateTime _$fetchedAt(ProviderModelsEntry v) => v.fetchedAt;
  static const Field<ProviderModelsEntry, DateTime> _f$fetchedAt = Field(
    'fetchedAt',
    _$fetchedAt,
    key: r'fetched_at',
  );
  static List<ProviderModelInfo> _$models(ProviderModelsEntry v) => v.models;
  static const Field<ProviderModelsEntry, List<ProviderModelInfo>> _f$models =
      Field('models', _$models);

  @override
  final MappableFields<ProviderModelsEntry> fields = const {
    #fetchedAt: _f$fetchedAt,
    #models: _f$models,
  };

  static ProviderModelsEntry _instantiate(DecodingData data) {
    return ProviderModelsEntry(
      fetchedAt: data.dec(_f$fetchedAt),
      models: data.dec(_f$models),
    );
  }

  @override
  final Function instantiate = _instantiate;

  static ProviderModelsEntry fromMap(Map<String, dynamic> map) {
    return ensureInitialized().decodeMap<ProviderModelsEntry>(map);
  }

  static ProviderModelsEntry fromJson(String json) {
    return ensureInitialized().decodeJson<ProviderModelsEntry>(json);
  }
}

mixin ProviderModelsEntryMappable {
  String toJson() {
    return ProviderModelsEntryMapper.ensureInitialized()
        .encodeJson<ProviderModelsEntry>(this as ProviderModelsEntry);
  }

  Map<String, dynamic> toMap() {
    return ProviderModelsEntryMapper.ensureInitialized()
        .encodeMap<ProviderModelsEntry>(this as ProviderModelsEntry);
  }

  ProviderModelsEntryCopyWith<
    ProviderModelsEntry,
    ProviderModelsEntry,
    ProviderModelsEntry
  >
  get copyWith =>
      _ProviderModelsEntryCopyWithImpl<
        ProviderModelsEntry,
        ProviderModelsEntry
      >(this as ProviderModelsEntry, $identity, $identity);
  @override
  String toString() {
    return ProviderModelsEntryMapper.ensureInitialized().stringifyValue(
      this as ProviderModelsEntry,
    );
  }

  @override
  bool operator ==(Object other) {
    return ProviderModelsEntryMapper.ensureInitialized().equalsValue(
      this as ProviderModelsEntry,
      other,
    );
  }

  @override
  int get hashCode {
    return ProviderModelsEntryMapper.ensureInitialized().hashValue(
      this as ProviderModelsEntry,
    );
  }
}

extension ProviderModelsEntryValueCopy<$R, $Out>
    on ObjectCopyWith<$R, ProviderModelsEntry, $Out> {
  ProviderModelsEntryCopyWith<$R, ProviderModelsEntry, $Out>
  get $asProviderModelsEntry => $base.as(
    (v, t, t2) => _ProviderModelsEntryCopyWithImpl<$R, $Out>(v, t, t2),
  );
}

abstract class ProviderModelsEntryCopyWith<
  $R,
  $In extends ProviderModelsEntry,
  $Out
>
    implements ClassCopyWith<$R, $In, $Out> {
  ListCopyWith<
    $R,
    ProviderModelInfo,
    ProviderModelInfoCopyWith<$R, ProviderModelInfo, ProviderModelInfo>
  >
  get models;
  $R call({DateTime? fetchedAt, List<ProviderModelInfo>? models});
  ProviderModelsEntryCopyWith<$R2, $In, $Out2> $chain<$R2, $Out2>(
    Then<$Out2, $R2> t,
  );
}

class _ProviderModelsEntryCopyWithImpl<$R, $Out>
    extends ClassCopyWithBase<$R, ProviderModelsEntry, $Out>
    implements ProviderModelsEntryCopyWith<$R, ProviderModelsEntry, $Out> {
  _ProviderModelsEntryCopyWithImpl(super.value, super.then, super.then2);

  @override
  late final ClassMapperBase<ProviderModelsEntry> $mapper =
      ProviderModelsEntryMapper.ensureInitialized();
  @override
  ListCopyWith<
    $R,
    ProviderModelInfo,
    ProviderModelInfoCopyWith<$R, ProviderModelInfo, ProviderModelInfo>
  >
  get models => ListCopyWith(
    $value.models,
    (v, t) => v.copyWith.$chain(t),
    (v) => call(models: v),
  );
  @override
  $R call({DateTime? fetchedAt, List<ProviderModelInfo>? models}) => $apply(
    FieldCopyWithData({
      if (fetchedAt != null) #fetchedAt: fetchedAt,
      if (models != null) #models: models,
    }),
  );
  @override
  ProviderModelsEntry $make(CopyWithData data) => ProviderModelsEntry(
    fetchedAt: data.get(#fetchedAt, or: $value.fetchedAt),
    models: data.get(#models, or: $value.models),
  );

  @override
  ProviderModelsEntryCopyWith<$R2, ProviderModelsEntry, $Out2>
  $chain<$R2, $Out2>(Then<$Out2, $R2> t) =>
      _ProviderModelsEntryCopyWithImpl<$R2, $Out2>($value, $cast, t);
}

