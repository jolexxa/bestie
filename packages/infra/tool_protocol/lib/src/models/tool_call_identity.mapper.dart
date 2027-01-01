// coverage:ignore-file
// GENERATED CODE - DO NOT MODIFY BY HAND
// dart format off
// ignore_for_file: type=lint
// ignore_for_file: invalid_use_of_protected_member
// ignore_for_file: unused_element, unnecessary_cast, override_on_non_overriding_member
// ignore_for_file: strict_raw_type, inference_failure_on_untyped_parameter

part of 'tool_call_identity.dart';

class ToolCallIdentityMapper extends ClassMapperBase<ToolCallIdentity> {
  ToolCallIdentityMapper._();

  static ToolCallIdentityMapper? _instance;
  static ToolCallIdentityMapper ensureInitialized() {
    if (_instance == null) {
      MapperContainer.globals.use(_instance = ToolCallIdentityMapper._());
    }
    return _instance!;
  }

  @override
  final String id = 'ToolCallIdentity';

  static String _$conversationId(ToolCallIdentity v) => v.conversationId;
  static const Field<ToolCallIdentity, String> _f$conversationId = Field(
    'conversationId',
    _$conversationId,
  );
  static String _$agentId(ToolCallIdentity v) => v.agentId;
  static const Field<ToolCallIdentity, String> _f$agentId = Field(
    'agentId',
    _$agentId,
  );
  static String _$responseId(ToolCallIdentity v) => v.responseId;
  static const Field<ToolCallIdentity, String> _f$responseId = Field(
    'responseId',
    _$responseId,
  );
  static String _$callId(ToolCallIdentity v) => v.callId;
  static const Field<ToolCallIdentity, String> _f$callId = Field(
    'callId',
    _$callId,
  );

  @override
  final MappableFields<ToolCallIdentity> fields = const {
    #conversationId: _f$conversationId,
    #agentId: _f$agentId,
    #responseId: _f$responseId,
    #callId: _f$callId,
  };

  static ToolCallIdentity _instantiate(DecodingData data) {
    return ToolCallIdentity(
      conversationId: data.dec(_f$conversationId),
      agentId: data.dec(_f$agentId),
      responseId: data.dec(_f$responseId),
      callId: data.dec(_f$callId),
    );
  }

  @override
  final Function instantiate = _instantiate;

  static ToolCallIdentity fromMap(Map<String, dynamic> map) {
    return ensureInitialized().decodeMap<ToolCallIdentity>(map);
  }

  static ToolCallIdentity fromJson(String json) {
    return ensureInitialized().decodeJson<ToolCallIdentity>(json);
  }
}

mixin ToolCallIdentityMappable {
  String toJson() {
    return ToolCallIdentityMapper.ensureInitialized()
        .encodeJson<ToolCallIdentity>(this as ToolCallIdentity);
  }

  Map<String, dynamic> toMap() {
    return ToolCallIdentityMapper.ensureInitialized()
        .encodeMap<ToolCallIdentity>(this as ToolCallIdentity);
  }

  ToolCallIdentityCopyWith<ToolCallIdentity, ToolCallIdentity, ToolCallIdentity>
  get copyWith =>
      _ToolCallIdentityCopyWithImpl<ToolCallIdentity, ToolCallIdentity>(
        this as ToolCallIdentity,
        $identity,
        $identity,
      );
  @override
  String toString() {
    return ToolCallIdentityMapper.ensureInitialized().stringifyValue(
      this as ToolCallIdentity,
    );
  }

  @override
  bool operator ==(Object other) {
    return ToolCallIdentityMapper.ensureInitialized().equalsValue(
      this as ToolCallIdentity,
      other,
    );
  }

  @override
  int get hashCode {
    return ToolCallIdentityMapper.ensureInitialized().hashValue(
      this as ToolCallIdentity,
    );
  }
}

extension ToolCallIdentityValueCopy<$R, $Out>
    on ObjectCopyWith<$R, ToolCallIdentity, $Out> {
  ToolCallIdentityCopyWith<$R, ToolCallIdentity, $Out>
  get $asToolCallIdentity =>
      $base.as((v, t, t2) => _ToolCallIdentityCopyWithImpl<$R, $Out>(v, t, t2));
}

abstract class ToolCallIdentityCopyWith<$R, $In extends ToolCallIdentity, $Out>
    implements ClassCopyWith<$R, $In, $Out> {
  $R call({
    String? conversationId,
    String? agentId,
    String? responseId,
    String? callId,
  });
  ToolCallIdentityCopyWith<$R2, $In, $Out2> $chain<$R2, $Out2>(
    Then<$Out2, $R2> t,
  );
}

class _ToolCallIdentityCopyWithImpl<$R, $Out>
    extends ClassCopyWithBase<$R, ToolCallIdentity, $Out>
    implements ToolCallIdentityCopyWith<$R, ToolCallIdentity, $Out> {
  _ToolCallIdentityCopyWithImpl(super.value, super.then, super.then2);

  @override
  late final ClassMapperBase<ToolCallIdentity> $mapper =
      ToolCallIdentityMapper.ensureInitialized();
  @override
  $R call({
    String? conversationId,
    String? agentId,
    String? responseId,
    String? callId,
  }) => $apply(
    FieldCopyWithData({
      if (conversationId != null) #conversationId: conversationId,
      if (agentId != null) #agentId: agentId,
      if (responseId != null) #responseId: responseId,
      if (callId != null) #callId: callId,
    }),
  );
  @override
  ToolCallIdentity $make(CopyWithData data) => ToolCallIdentity(
    conversationId: data.get(#conversationId, or: $value.conversationId),
    agentId: data.get(#agentId, or: $value.agentId),
    responseId: data.get(#responseId, or: $value.responseId),
    callId: data.get(#callId, or: $value.callId),
  );

  @override
  ToolCallIdentityCopyWith<$R2, ToolCallIdentity, $Out2> $chain<$R2, $Out2>(
    Then<$Out2, $R2> t,
  ) => _ToolCallIdentityCopyWithImpl<$R2, $Out2>($value, $cast, t);
}

