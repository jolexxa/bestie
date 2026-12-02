// coverage:ignore-file
// GENERATED CODE - DO NOT MODIFY BY HAND
// dart format off
// ignore_for_file: type=lint
// ignore_for_file: invalid_use_of_protected_member
// ignore_for_file: unused_element, unnecessary_cast, override_on_non_overriding_member
// ignore_for_file: strict_raw_type, inference_failure_on_untyped_parameter

part of 'neuralwatt_settings.dart';

class NeuralwattSettingsMapper extends ClassMapperBase<NeuralwattSettings> {
  NeuralwattSettingsMapper._();

  static NeuralwattSettingsMapper? _instance;
  static NeuralwattSettingsMapper ensureInitialized() {
    if (_instance == null) {
      MapperContainer.globals.use(_instance = NeuralwattSettingsMapper._());
    }
    return _instance!;
  }

  @override
  final String id = 'NeuralwattSettings';

  static String _$apiKey(NeuralwattSettings v) => v.apiKey;
  static const Field<NeuralwattSettings, String> _f$apiKey = Field(
    'apiKey',
    _$apiKey,
  );

  @override
  final MappableFields<NeuralwattSettings> fields = const {#apiKey: _f$apiKey};

  static NeuralwattSettings _instantiate(DecodingData data) {
    return NeuralwattSettings(apiKey: data.dec(_f$apiKey));
  }

  @override
  final Function instantiate = _instantiate;

  static NeuralwattSettings fromMap(Map<String, dynamic> map) {
    return ensureInitialized().decodeMap<NeuralwattSettings>(map);
  }

  static NeuralwattSettings fromJson(String json) {
    return ensureInitialized().decodeJson<NeuralwattSettings>(json);
  }
}

mixin NeuralwattSettingsMappable {
  String toJson() {
    return NeuralwattSettingsMapper.ensureInitialized()
        .encodeJson<NeuralwattSettings>(this as NeuralwattSettings);
  }

  Map<String, dynamic> toMap() {
    return NeuralwattSettingsMapper.ensureInitialized()
        .encodeMap<NeuralwattSettings>(this as NeuralwattSettings);
  }

  NeuralwattSettingsCopyWith<
    NeuralwattSettings,
    NeuralwattSettings,
    NeuralwattSettings
  >
  get copyWith =>
      _NeuralwattSettingsCopyWithImpl<NeuralwattSettings, NeuralwattSettings>(
        this as NeuralwattSettings,
        $identity,
        $identity,
      );
  @override
  String toString() {
    return NeuralwattSettingsMapper.ensureInitialized().stringifyValue(
      this as NeuralwattSettings,
    );
  }

  @override
  bool operator ==(Object other) {
    return NeuralwattSettingsMapper.ensureInitialized().equalsValue(
      this as NeuralwattSettings,
      other,
    );
  }

  @override
  int get hashCode {
    return NeuralwattSettingsMapper.ensureInitialized().hashValue(
      this as NeuralwattSettings,
    );
  }
}

extension NeuralwattSettingsValueCopy<$R, $Out>
    on ObjectCopyWith<$R, NeuralwattSettings, $Out> {
  NeuralwattSettingsCopyWith<$R, NeuralwattSettings, $Out>
  get $asNeuralwattSettings => $base.as(
    (v, t, t2) => _NeuralwattSettingsCopyWithImpl<$R, $Out>(v, t, t2),
  );
}

abstract class NeuralwattSettingsCopyWith<
  $R,
  $In extends NeuralwattSettings,
  $Out
>
    implements ClassCopyWith<$R, $In, $Out> {
  $R call({String? apiKey});
  NeuralwattSettingsCopyWith<$R2, $In, $Out2> $chain<$R2, $Out2>(
    Then<$Out2, $R2> t,
  );
}

class _NeuralwattSettingsCopyWithImpl<$R, $Out>
    extends ClassCopyWithBase<$R, NeuralwattSettings, $Out>
    implements NeuralwattSettingsCopyWith<$R, NeuralwattSettings, $Out> {
  _NeuralwattSettingsCopyWithImpl(super.value, super.then, super.then2);

  @override
  late final ClassMapperBase<NeuralwattSettings> $mapper =
      NeuralwattSettingsMapper.ensureInitialized();
  @override
  $R call({String? apiKey}) =>
      $apply(FieldCopyWithData({if (apiKey != null) #apiKey: apiKey}));
  @override
  NeuralwattSettings $make(CopyWithData data) =>
      NeuralwattSettings(apiKey: data.get(#apiKey, or: $value.apiKey));

  @override
  NeuralwattSettingsCopyWith<$R2, NeuralwattSettings, $Out2> $chain<$R2, $Out2>(
    Then<$Out2, $R2> t,
  ) => _NeuralwattSettingsCopyWithImpl<$R2, $Out2>($value, $cast, t);
}

