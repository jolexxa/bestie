// coverage:ignore-file
// GENERATED CODE - DO NOT MODIFY BY HAND
// dart format off
// ignore_for_file: type=lint
// ignore_for_file: invalid_use_of_protected_member
// ignore_for_file: unused_element, unnecessary_cast, override_on_non_overriding_member
// ignore_for_file: strict_raw_type, inference_failure_on_untyped_parameter

part of 'open_ai_endpoint_draft.dart';

class OpenAiEndpointDraftMapper extends ClassMapperBase<OpenAiEndpointDraft> {
  OpenAiEndpointDraftMapper._();

  static OpenAiEndpointDraftMapper? _instance;
  static OpenAiEndpointDraftMapper ensureInitialized() {
    if (_instance == null) {
      MapperContainer.globals.use(_instance = OpenAiEndpointDraftMapper._());
    }
    return _instance!;
  }

  @override
  final String id = 'OpenAiEndpointDraft';

  static String _$baseUrl(OpenAiEndpointDraft v) => v.baseUrl;
  static const Field<OpenAiEndpointDraft, String> _f$baseUrl = Field(
    'baseUrl',
    _$baseUrl,
    opt: true,
    def: '',
  );
  static String _$apiKey(OpenAiEndpointDraft v) => v.apiKey;
  static const Field<OpenAiEndpointDraft, String> _f$apiKey = Field(
    'apiKey',
    _$apiKey,
    opt: true,
    def: '',
  );

  @override
  final MappableFields<OpenAiEndpointDraft> fields = const {
    #baseUrl: _f$baseUrl,
    #apiKey: _f$apiKey,
  };

  static OpenAiEndpointDraft _instantiate(DecodingData data) {
    return OpenAiEndpointDraft(
      baseUrl: data.dec(_f$baseUrl),
      apiKey: data.dec(_f$apiKey),
    );
  }

  @override
  final Function instantiate = _instantiate;

  static OpenAiEndpointDraft fromMap(Map<String, dynamic> map) {
    return ensureInitialized().decodeMap<OpenAiEndpointDraft>(map);
  }

  static OpenAiEndpointDraft fromJson(String json) {
    return ensureInitialized().decodeJson<OpenAiEndpointDraft>(json);
  }
}

mixin OpenAiEndpointDraftMappable {
  String toJson() {
    return OpenAiEndpointDraftMapper.ensureInitialized()
        .encodeJson<OpenAiEndpointDraft>(this as OpenAiEndpointDraft);
  }

  Map<String, dynamic> toMap() {
    return OpenAiEndpointDraftMapper.ensureInitialized()
        .encodeMap<OpenAiEndpointDraft>(this as OpenAiEndpointDraft);
  }

  OpenAiEndpointDraftCopyWith<
    OpenAiEndpointDraft,
    OpenAiEndpointDraft,
    OpenAiEndpointDraft
  >
  get copyWith =>
      _OpenAiEndpointDraftCopyWithImpl<
        OpenAiEndpointDraft,
        OpenAiEndpointDraft
      >(this as OpenAiEndpointDraft, $identity, $identity);
  @override
  String toString() {
    return OpenAiEndpointDraftMapper.ensureInitialized().stringifyValue(
      this as OpenAiEndpointDraft,
    );
  }

  @override
  bool operator ==(Object other) {
    return OpenAiEndpointDraftMapper.ensureInitialized().equalsValue(
      this as OpenAiEndpointDraft,
      other,
    );
  }

  @override
  int get hashCode {
    return OpenAiEndpointDraftMapper.ensureInitialized().hashValue(
      this as OpenAiEndpointDraft,
    );
  }
}

extension OpenAiEndpointDraftValueCopy<$R, $Out>
    on ObjectCopyWith<$R, OpenAiEndpointDraft, $Out> {
  OpenAiEndpointDraftCopyWith<$R, OpenAiEndpointDraft, $Out>
  get $asOpenAiEndpointDraft => $base.as(
    (v, t, t2) => _OpenAiEndpointDraftCopyWithImpl<$R, $Out>(v, t, t2),
  );
}

abstract class OpenAiEndpointDraftCopyWith<
  $R,
  $In extends OpenAiEndpointDraft,
  $Out
>
    implements ClassCopyWith<$R, $In, $Out> {
  $R call({String? baseUrl, String? apiKey});
  OpenAiEndpointDraftCopyWith<$R2, $In, $Out2> $chain<$R2, $Out2>(
    Then<$Out2, $R2> t,
  );
}

class _OpenAiEndpointDraftCopyWithImpl<$R, $Out>
    extends ClassCopyWithBase<$R, OpenAiEndpointDraft, $Out>
    implements OpenAiEndpointDraftCopyWith<$R, OpenAiEndpointDraft, $Out> {
  _OpenAiEndpointDraftCopyWithImpl(super.value, super.then, super.then2);

  @override
  late final ClassMapperBase<OpenAiEndpointDraft> $mapper =
      OpenAiEndpointDraftMapper.ensureInitialized();
  @override
  $R call({String? baseUrl, String? apiKey}) => $apply(
    FieldCopyWithData({
      if (baseUrl != null) #baseUrl: baseUrl,
      if (apiKey != null) #apiKey: apiKey,
    }),
  );
  @override
  OpenAiEndpointDraft $make(CopyWithData data) => OpenAiEndpointDraft(
    baseUrl: data.get(#baseUrl, or: $value.baseUrl),
    apiKey: data.get(#apiKey, or: $value.apiKey),
  );

  @override
  OpenAiEndpointDraftCopyWith<$R2, OpenAiEndpointDraft, $Out2>
  $chain<$R2, $Out2>(Then<$Out2, $R2> t) =>
      _OpenAiEndpointDraftCopyWithImpl<$R2, $Out2>($value, $cast, t);
}

