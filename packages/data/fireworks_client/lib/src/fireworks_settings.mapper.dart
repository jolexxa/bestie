// coverage:ignore-file
// GENERATED CODE - DO NOT MODIFY BY HAND
// dart format off
// ignore_for_file: type=lint
// ignore_for_file: invalid_use_of_protected_member
// ignore_for_file: unused_element, unnecessary_cast, override_on_non_overriding_member
// ignore_for_file: strict_raw_type, inference_failure_on_untyped_parameter

part of 'fireworks_settings.dart';

class FireworksSettingsMapper extends ClassMapperBase<FireworksSettings> {
  FireworksSettingsMapper._();

  static FireworksSettingsMapper? _instance;
  static FireworksSettingsMapper ensureInitialized() {
    if (_instance == null) {
      MapperContainer.globals.use(_instance = FireworksSettingsMapper._());
    }
    return _instance!;
  }

  @override
  final String id = 'FireworksSettings';

  static String _$apiKey(FireworksSettings v) => v.apiKey;
  static const Field<FireworksSettings, String> _f$apiKey = Field(
    'apiKey',
    _$apiKey,
  );

  @override
  final MappableFields<FireworksSettings> fields = const {#apiKey: _f$apiKey};

  static FireworksSettings _instantiate(DecodingData data) {
    return FireworksSettings(apiKey: data.dec(_f$apiKey));
  }

  @override
  final Function instantiate = _instantiate;

  static FireworksSettings fromMap(Map<String, dynamic> map) {
    return ensureInitialized().decodeMap<FireworksSettings>(map);
  }

  static FireworksSettings fromJson(String json) {
    return ensureInitialized().decodeJson<FireworksSettings>(json);
  }
}

mixin FireworksSettingsMappable {
  String toJson() {
    return FireworksSettingsMapper.ensureInitialized()
        .encodeJson<FireworksSettings>(this as FireworksSettings);
  }

  Map<String, dynamic> toMap() {
    return FireworksSettingsMapper.ensureInitialized()
        .encodeMap<FireworksSettings>(this as FireworksSettings);
  }

  FireworksSettingsCopyWith<
    FireworksSettings,
    FireworksSettings,
    FireworksSettings
  >
  get copyWith =>
      _FireworksSettingsCopyWithImpl<FireworksSettings, FireworksSettings>(
        this as FireworksSettings,
        $identity,
        $identity,
      );
  @override
  String toString() {
    return FireworksSettingsMapper.ensureInitialized().stringifyValue(
      this as FireworksSettings,
    );
  }

  @override
  bool operator ==(Object other) {
    return FireworksSettingsMapper.ensureInitialized().equalsValue(
      this as FireworksSettings,
      other,
    );
  }

  @override
  int get hashCode {
    return FireworksSettingsMapper.ensureInitialized().hashValue(
      this as FireworksSettings,
    );
  }
}

extension FireworksSettingsValueCopy<$R, $Out>
    on ObjectCopyWith<$R, FireworksSettings, $Out> {
  FireworksSettingsCopyWith<$R, FireworksSettings, $Out>
  get $asFireworksSettings => $base.as(
    (v, t, t2) => _FireworksSettingsCopyWithImpl<$R, $Out>(v, t, t2),
  );
}

abstract class FireworksSettingsCopyWith<
  $R,
  $In extends FireworksSettings,
  $Out
>
    implements ClassCopyWith<$R, $In, $Out> {
  $R call({String? apiKey});
  FireworksSettingsCopyWith<$R2, $In, $Out2> $chain<$R2, $Out2>(
    Then<$Out2, $R2> t,
  );
}

class _FireworksSettingsCopyWithImpl<$R, $Out>
    extends ClassCopyWithBase<$R, FireworksSettings, $Out>
    implements FireworksSettingsCopyWith<$R, FireworksSettings, $Out> {
  _FireworksSettingsCopyWithImpl(super.value, super.then, super.then2);

  @override
  late final ClassMapperBase<FireworksSettings> $mapper =
      FireworksSettingsMapper.ensureInitialized();
  @override
  $R call({String? apiKey}) =>
      $apply(FieldCopyWithData({if (apiKey != null) #apiKey: apiKey}));
  @override
  FireworksSettings $make(CopyWithData data) =>
      FireworksSettings(apiKey: data.get(#apiKey, or: $value.apiKey));

  @override
  FireworksSettingsCopyWith<$R2, FireworksSettings, $Out2> $chain<$R2, $Out2>(
    Then<$Out2, $R2> t,
  ) => _FireworksSettingsCopyWithImpl<$R2, $Out2>($value, $cast, t);
}

