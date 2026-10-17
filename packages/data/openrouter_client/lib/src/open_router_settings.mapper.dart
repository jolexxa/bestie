// coverage:ignore-file
// GENERATED CODE - DO NOT MODIFY BY HAND
// dart format off
// ignore_for_file: type=lint
// ignore_for_file: invalid_use_of_protected_member
// ignore_for_file: unused_element, unnecessary_cast, override_on_non_overriding_member
// ignore_for_file: strict_raw_type, inference_failure_on_untyped_parameter

part of 'open_router_settings.dart';

class OpenRouterSettingsMapper extends ClassMapperBase<OpenRouterSettings> {
  OpenRouterSettingsMapper._();

  static OpenRouterSettingsMapper? _instance;
  static OpenRouterSettingsMapper ensureInitialized() {
    if (_instance == null) {
      MapperContainer.globals.use(_instance = OpenRouterSettingsMapper._());
    }
    return _instance!;
  }

  @override
  final String id = 'OpenRouterSettings';

  static String _$apiKey(OpenRouterSettings v) => v.apiKey;
  static const Field<OpenRouterSettings, String> _f$apiKey = Field(
    'apiKey',
    _$apiKey,
  );

  @override
  final MappableFields<OpenRouterSettings> fields = const {#apiKey: _f$apiKey};

  static OpenRouterSettings _instantiate(DecodingData data) {
    return OpenRouterSettings(apiKey: data.dec(_f$apiKey));
  }

  @override
  final Function instantiate = _instantiate;

  static OpenRouterSettings fromMap(Map<String, dynamic> map) {
    return ensureInitialized().decodeMap<OpenRouterSettings>(map);
  }

  static OpenRouterSettings fromJson(String json) {
    return ensureInitialized().decodeJson<OpenRouterSettings>(json);
  }
}

mixin OpenRouterSettingsMappable {
  String toJson() {
    return OpenRouterSettingsMapper.ensureInitialized()
        .encodeJson<OpenRouterSettings>(this as OpenRouterSettings);
  }

  Map<String, dynamic> toMap() {
    return OpenRouterSettingsMapper.ensureInitialized()
        .encodeMap<OpenRouterSettings>(this as OpenRouterSettings);
  }

  OpenRouterSettingsCopyWith<
    OpenRouterSettings,
    OpenRouterSettings,
    OpenRouterSettings
  >
  get copyWith =>
      _OpenRouterSettingsCopyWithImpl<OpenRouterSettings, OpenRouterSettings>(
        this as OpenRouterSettings,
        $identity,
        $identity,
      );
  @override
  String toString() {
    return OpenRouterSettingsMapper.ensureInitialized().stringifyValue(
      this as OpenRouterSettings,
    );
  }

  @override
  bool operator ==(Object other) {
    return OpenRouterSettingsMapper.ensureInitialized().equalsValue(
      this as OpenRouterSettings,
      other,
    );
  }

  @override
  int get hashCode {
    return OpenRouterSettingsMapper.ensureInitialized().hashValue(
      this as OpenRouterSettings,
    );
  }
}

extension OpenRouterSettingsValueCopy<$R, $Out>
    on ObjectCopyWith<$R, OpenRouterSettings, $Out> {
  OpenRouterSettingsCopyWith<$R, OpenRouterSettings, $Out>
  get $asOpenRouterSettings => $base.as(
    (v, t, t2) => _OpenRouterSettingsCopyWithImpl<$R, $Out>(v, t, t2),
  );
}

abstract class OpenRouterSettingsCopyWith<
  $R,
  $In extends OpenRouterSettings,
  $Out
>
    implements ClassCopyWith<$R, $In, $Out> {
  $R call({String? apiKey});
  OpenRouterSettingsCopyWith<$R2, $In, $Out2> $chain<$R2, $Out2>(
    Then<$Out2, $R2> t,
  );
}

class _OpenRouterSettingsCopyWithImpl<$R, $Out>
    extends ClassCopyWithBase<$R, OpenRouterSettings, $Out>
    implements OpenRouterSettingsCopyWith<$R, OpenRouterSettings, $Out> {
  _OpenRouterSettingsCopyWithImpl(super.value, super.then, super.then2);

  @override
  late final ClassMapperBase<OpenRouterSettings> $mapper =
      OpenRouterSettingsMapper.ensureInitialized();
  @override
  $R call({String? apiKey}) =>
      $apply(FieldCopyWithData({if (apiKey != null) #apiKey: apiKey}));
  @override
  OpenRouterSettings $make(CopyWithData data) =>
      OpenRouterSettings(apiKey: data.get(#apiKey, or: $value.apiKey));

  @override
  OpenRouterSettingsCopyWith<$R2, OpenRouterSettings, $Out2> $chain<$R2, $Out2>(
    Then<$Out2, $R2> t,
  ) => _OpenRouterSettingsCopyWithImpl<$R2, $Out2>($value, $cast, t);
}

