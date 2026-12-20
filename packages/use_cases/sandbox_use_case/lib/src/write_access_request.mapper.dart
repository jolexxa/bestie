// coverage:ignore-file
// GENERATED CODE - DO NOT MODIFY BY HAND
// dart format off
// ignore_for_file: type=lint
// ignore_for_file: invalid_use_of_protected_member
// ignore_for_file: unused_element, unnecessary_cast, override_on_non_overriding_member
// ignore_for_file: strict_raw_type, inference_failure_on_untyped_parameter

part of 'write_access_request.dart';

class WriteAccessRequestMapper extends ClassMapperBase<WriteAccessRequest> {
  WriteAccessRequestMapper._();

  static WriteAccessRequestMapper? _instance;
  static WriteAccessRequestMapper ensureInitialized() {
    if (_instance == null) {
      MapperContainer.globals.use(_instance = WriteAccessRequestMapper._());
    }
    return _instance!;
  }

  @override
  final String id = 'WriteAccessRequest';

  static String _$id(WriteAccessRequest v) => v.id;
  static const Field<WriteAccessRequest, String> _f$id = Field('id', _$id);
  static String _$path(WriteAccessRequest v) => v.path;
  static const Field<WriteAccessRequest, String> _f$path = Field(
    'path',
    _$path,
  );
  static String _$shownPath(WriteAccessRequest v) => v.shownPath;
  static const Field<WriteAccessRequest, String> _f$shownPath = Field(
    'shownPath',
    _$shownPath,
  );
  static String _$reason(WriteAccessRequest v) => v.reason;
  static const Field<WriteAccessRequest, String> _f$reason = Field(
    'reason',
    _$reason,
  );
  static String _$agentId(WriteAccessRequest v) => v.agentId;
  static const Field<WriteAccessRequest, String> _f$agentId = Field(
    'agentId',
    _$agentId,
  );
  static String? _$callId(WriteAccessRequest v) => v.callId;
  static const Field<WriteAccessRequest, String> _f$callId = Field(
    'callId',
    _$callId,
    opt: true,
  );

  @override
  final MappableFields<WriteAccessRequest> fields = const {
    #id: _f$id,
    #path: _f$path,
    #shownPath: _f$shownPath,
    #reason: _f$reason,
    #agentId: _f$agentId,
    #callId: _f$callId,
  };

  static WriteAccessRequest _instantiate(DecodingData data) {
    return WriteAccessRequest(
      id: data.dec(_f$id),
      path: data.dec(_f$path),
      shownPath: data.dec(_f$shownPath),
      reason: data.dec(_f$reason),
      agentId: data.dec(_f$agentId),
      callId: data.dec(_f$callId),
    );
  }

  @override
  final Function instantiate = _instantiate;

  static WriteAccessRequest fromMap(Map<String, dynamic> map) {
    return ensureInitialized().decodeMap<WriteAccessRequest>(map);
  }

  static WriteAccessRequest fromJson(String json) {
    return ensureInitialized().decodeJson<WriteAccessRequest>(json);
  }
}

mixin WriteAccessRequestMappable {
  String toJson() {
    return WriteAccessRequestMapper.ensureInitialized()
        .encodeJson<WriteAccessRequest>(this as WriteAccessRequest);
  }

  Map<String, dynamic> toMap() {
    return WriteAccessRequestMapper.ensureInitialized()
        .encodeMap<WriteAccessRequest>(this as WriteAccessRequest);
  }

  WriteAccessRequestCopyWith<
    WriteAccessRequest,
    WriteAccessRequest,
    WriteAccessRequest
  >
  get copyWith =>
      _WriteAccessRequestCopyWithImpl<WriteAccessRequest, WriteAccessRequest>(
        this as WriteAccessRequest,
        $identity,
        $identity,
      );
  @override
  String toString() {
    return WriteAccessRequestMapper.ensureInitialized().stringifyValue(
      this as WriteAccessRequest,
    );
  }

  @override
  bool operator ==(Object other) {
    return WriteAccessRequestMapper.ensureInitialized().equalsValue(
      this as WriteAccessRequest,
      other,
    );
  }

  @override
  int get hashCode {
    return WriteAccessRequestMapper.ensureInitialized().hashValue(
      this as WriteAccessRequest,
    );
  }
}

extension WriteAccessRequestValueCopy<$R, $Out>
    on ObjectCopyWith<$R, WriteAccessRequest, $Out> {
  WriteAccessRequestCopyWith<$R, WriteAccessRequest, $Out>
  get $asWriteAccessRequest => $base.as(
    (v, t, t2) => _WriteAccessRequestCopyWithImpl<$R, $Out>(v, t, t2),
  );
}

abstract class WriteAccessRequestCopyWith<
  $R,
  $In extends WriteAccessRequest,
  $Out
>
    implements ClassCopyWith<$R, $In, $Out> {
  $R call({
    String? id,
    String? path,
    String? shownPath,
    String? reason,
    String? agentId,
    String? callId,
  });
  WriteAccessRequestCopyWith<$R2, $In, $Out2> $chain<$R2, $Out2>(
    Then<$Out2, $R2> t,
  );
}

class _WriteAccessRequestCopyWithImpl<$R, $Out>
    extends ClassCopyWithBase<$R, WriteAccessRequest, $Out>
    implements WriteAccessRequestCopyWith<$R, WriteAccessRequest, $Out> {
  _WriteAccessRequestCopyWithImpl(super.value, super.then, super.then2);

  @override
  late final ClassMapperBase<WriteAccessRequest> $mapper =
      WriteAccessRequestMapper.ensureInitialized();
  @override
  $R call({
    String? id,
    String? path,
    String? shownPath,
    String? reason,
    String? agentId,
    Object? callId = $none,
  }) => $apply(
    FieldCopyWithData({
      if (id != null) #id: id,
      if (path != null) #path: path,
      if (shownPath != null) #shownPath: shownPath,
      if (reason != null) #reason: reason,
      if (agentId != null) #agentId: agentId,
      if (callId != $none) #callId: callId,
    }),
  );
  @override
  WriteAccessRequest $make(CopyWithData data) => WriteAccessRequest(
    id: data.get(#id, or: $value.id),
    path: data.get(#path, or: $value.path),
    shownPath: data.get(#shownPath, or: $value.shownPath),
    reason: data.get(#reason, or: $value.reason),
    agentId: data.get(#agentId, or: $value.agentId),
    callId: data.get(#callId, or: $value.callId),
  );

  @override
  WriteAccessRequestCopyWith<$R2, WriteAccessRequest, $Out2> $chain<$R2, $Out2>(
    Then<$Out2, $R2> t,
  ) => _WriteAccessRequestCopyWithImpl<$R2, $Out2>($value, $cast, t);
}

