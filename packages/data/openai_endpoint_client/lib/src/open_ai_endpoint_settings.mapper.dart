// coverage:ignore-file
// GENERATED CODE - DO NOT MODIFY BY HAND
// dart format off
// ignore_for_file: type=lint
// ignore_for_file: invalid_use_of_protected_member
// ignore_for_file: unused_element, unnecessary_cast, override_on_non_overriding_member
// ignore_for_file: strict_raw_type, inference_failure_on_untyped_parameter

part of 'open_ai_endpoint_settings.dart';

class OpenAiEndpointSettingsMapper
    extends ClassMapperBase<OpenAiEndpointSettings> {
  OpenAiEndpointSettingsMapper._();

  static OpenAiEndpointSettingsMapper? _instance;
  static OpenAiEndpointSettingsMapper ensureInitialized() {
    if (_instance == null) {
      MapperContainer.globals.use(_instance = OpenAiEndpointSettingsMapper._());
    }
    return _instance!;
  }

  @override
  final String id = 'OpenAiEndpointSettings';

  static Uri? _$baseUrl(OpenAiEndpointSettings v) => v.baseUrl;
  static const Field<OpenAiEndpointSettings, Uri> _f$baseUrl = Field(
    'baseUrl',
    _$baseUrl,
    opt: true,
  );
  static String? _$apiKey(OpenAiEndpointSettings v) => v.apiKey;
  static const Field<OpenAiEndpointSettings, String> _f$apiKey = Field(
    'apiKey',
    _$apiKey,
    opt: true,
  );
  static int _$contextWindow(OpenAiEndpointSettings v) => v.contextWindow;
  static const Field<OpenAiEndpointSettings, int> _f$contextWindow = Field(
    'contextWindow',
    _$contextWindow,
    opt: true,
    def: OpenAiEndpointSettings.defaultContextWindow,
  );

  @override
  final MappableFields<OpenAiEndpointSettings> fields = const {
    #baseUrl: _f$baseUrl,
    #apiKey: _f$apiKey,
    #contextWindow: _f$contextWindow,
  };

  static OpenAiEndpointSettings _instantiate(DecodingData data) {
    return OpenAiEndpointSettings(
      baseUrl: data.dec(_f$baseUrl),
      apiKey: data.dec(_f$apiKey),
      contextWindow: data.dec(_f$contextWindow),
    );
  }

  @override
  final Function instantiate = _instantiate;

  static OpenAiEndpointSettings fromMap(Map<String, dynamic> map) {
    return ensureInitialized().decodeMap<OpenAiEndpointSettings>(map);
  }

  static OpenAiEndpointSettings fromJson(String json) {
    return ensureInitialized().decodeJson<OpenAiEndpointSettings>(json);
  }
}

mixin OpenAiEndpointSettingsMappable {
  String toJson() {
    return OpenAiEndpointSettingsMapper.ensureInitialized()
        .encodeJson<OpenAiEndpointSettings>(this as OpenAiEndpointSettings);
  }

  Map<String, dynamic> toMap() {
    return OpenAiEndpointSettingsMapper.ensureInitialized()
        .encodeMap<OpenAiEndpointSettings>(this as OpenAiEndpointSettings);
  }

  OpenAiEndpointSettingsCopyWith<
    OpenAiEndpointSettings,
    OpenAiEndpointSettings,
    OpenAiEndpointSettings
  >
  get copyWith =>
      _OpenAiEndpointSettingsCopyWithImpl<
        OpenAiEndpointSettings,
        OpenAiEndpointSettings
      >(this as OpenAiEndpointSettings, $identity, $identity);
  @override
  String toString() {
    return OpenAiEndpointSettingsMapper.ensureInitialized().stringifyValue(
      this as OpenAiEndpointSettings,
    );
  }

  @override
  bool operator ==(Object other) {
    return OpenAiEndpointSettingsMapper.ensureInitialized().equalsValue(
      this as OpenAiEndpointSettings,
      other,
    );
  }

  @override
  int get hashCode {
    return OpenAiEndpointSettingsMapper.ensureInitialized().hashValue(
      this as OpenAiEndpointSettings,
    );
  }
}

extension OpenAiEndpointSettingsValueCopy<$R, $Out>
    on ObjectCopyWith<$R, OpenAiEndpointSettings, $Out> {
  OpenAiEndpointSettingsCopyWith<$R, OpenAiEndpointSettings, $Out>
  get $asOpenAiEndpointSettings => $base.as(
    (v, t, t2) => _OpenAiEndpointSettingsCopyWithImpl<$R, $Out>(v, t, t2),
  );
}

abstract class OpenAiEndpointSettingsCopyWith<
  $R,
  $In extends OpenAiEndpointSettings,
  $Out
>
    implements ClassCopyWith<$R, $In, $Out> {
  $R call({Uri? baseUrl, String? apiKey, int? contextWindow});
  OpenAiEndpointSettingsCopyWith<$R2, $In, $Out2> $chain<$R2, $Out2>(
    Then<$Out2, $R2> t,
  );
}

class _OpenAiEndpointSettingsCopyWithImpl<$R, $Out>
    extends ClassCopyWithBase<$R, OpenAiEndpointSettings, $Out>
    implements
        OpenAiEndpointSettingsCopyWith<$R, OpenAiEndpointSettings, $Out> {
  _OpenAiEndpointSettingsCopyWithImpl(super.value, super.then, super.then2);

  @override
  late final ClassMapperBase<OpenAiEndpointSettings> $mapper =
      OpenAiEndpointSettingsMapper.ensureInitialized();
  @override
  $R call({
    Object? baseUrl = $none,
    Object? apiKey = $none,
    int? contextWindow,
  }) => $apply(
    FieldCopyWithData({
      if (baseUrl != $none) #baseUrl: baseUrl,
      if (apiKey != $none) #apiKey: apiKey,
      if (contextWindow != null) #contextWindow: contextWindow,
    }),
  );
  @override
  OpenAiEndpointSettings $make(CopyWithData data) => OpenAiEndpointSettings(
    baseUrl: data.get(#baseUrl, or: $value.baseUrl),
    apiKey: data.get(#apiKey, or: $value.apiKey),
    contextWindow: data.get(#contextWindow, or: $value.contextWindow),
  );

  @override
  OpenAiEndpointSettingsCopyWith<$R2, OpenAiEndpointSettings, $Out2>
  $chain<$R2, $Out2>(Then<$Out2, $R2> t) =>
      _OpenAiEndpointSettingsCopyWithImpl<$R2, $Out2>($value, $cast, t);
}

