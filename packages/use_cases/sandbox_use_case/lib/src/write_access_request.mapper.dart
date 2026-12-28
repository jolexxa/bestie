// coverage:ignore-file
// GENERATED CODE - DO NOT MODIFY BY HAND
// dart format off
// ignore_for_file: type=lint
// ignore_for_file: invalid_use_of_protected_member
// ignore_for_file: unused_element, unnecessary_cast, override_on_non_overriding_member
// ignore_for_file: strict_raw_type, inference_failure_on_untyped_parameter

part of 'write_access_request.dart';

class AccessRequestMapper extends ClassMapperBase<AccessRequest> {
  AccessRequestMapper._();

  static AccessRequestMapper? _instance;
  static AccessRequestMapper ensureInitialized() {
    if (_instance == null) {
      MapperContainer.globals.use(_instance = AccessRequestMapper._());
    }
    return _instance!;
  }

  @override
  final String id = 'AccessRequest';

  static String _$id(AccessRequest v) => v.id;
  static const Field<AccessRequest, String> _f$id = Field('id', _$id);
  static String _$path(AccessRequest v) => v.path;
  static const Field<AccessRequest, String> _f$path = Field('path', _$path);
  static String _$shownPath(AccessRequest v) => v.shownPath;
  static const Field<AccessRequest, String> _f$shownPath = Field(
    'shownPath',
    _$shownPath,
  );
  static String _$reason(AccessRequest v) => v.reason;
  static const Field<AccessRequest, String> _f$reason = Field(
    'reason',
    _$reason,
  );
  static String _$agentId(AccessRequest v) => v.agentId;
  static const Field<AccessRequest, String> _f$agentId = Field(
    'agentId',
    _$agentId,
  );
  static String? _$callId(AccessRequest v) => v.callId;
  static const Field<AccessRequest, String> _f$callId = Field(
    'callId',
    _$callId,
    opt: true,
  );
  static bool _$create(AccessRequest v) => v.create;
  static const Field<AccessRequest, bool> _f$create = Field(
    'create',
    _$create,
    opt: true,
    def: false,
  );

  @override
  final MappableFields<AccessRequest> fields = const {
    #id: _f$id,
    #path: _f$path,
    #shownPath: _f$shownPath,
    #reason: _f$reason,
    #agentId: _f$agentId,
    #callId: _f$callId,
    #create: _f$create,
  };

  static AccessRequest _instantiate(DecodingData data) {
    return AccessRequest(
      id: data.dec(_f$id),
      path: data.dec(_f$path),
      shownPath: data.dec(_f$shownPath),
      reason: data.dec(_f$reason),
      agentId: data.dec(_f$agentId),
      callId: data.dec(_f$callId),
      create: data.dec(_f$create),
    );
  }

  @override
  final Function instantiate = _instantiate;

  static AccessRequest fromMap(Map<String, dynamic> map) {
    return ensureInitialized().decodeMap<AccessRequest>(map);
  }

  static AccessRequest fromJson(String json) {
    return ensureInitialized().decodeJson<AccessRequest>(json);
  }
}

mixin AccessRequestMappable {
  String toJson() {
    return AccessRequestMapper.ensureInitialized().encodeJson<AccessRequest>(
      this as AccessRequest,
    );
  }

  Map<String, dynamic> toMap() {
    return AccessRequestMapper.ensureInitialized().encodeMap<AccessRequest>(
      this as AccessRequest,
    );
  }

  AccessRequestCopyWith<AccessRequest, AccessRequest, AccessRequest>
  get copyWith => _AccessRequestCopyWithImpl<AccessRequest, AccessRequest>(
    this as AccessRequest,
    $identity,
    $identity,
  );
  @override
  String toString() {
    return AccessRequestMapper.ensureInitialized().stringifyValue(
      this as AccessRequest,
    );
  }

  @override
  bool operator ==(Object other) {
    return AccessRequestMapper.ensureInitialized().equalsValue(
      this as AccessRequest,
      other,
    );
  }

  @override
  int get hashCode {
    return AccessRequestMapper.ensureInitialized().hashValue(
      this as AccessRequest,
    );
  }
}

extension AccessRequestValueCopy<$R, $Out>
    on ObjectCopyWith<$R, AccessRequest, $Out> {
  AccessRequestCopyWith<$R, AccessRequest, $Out> get $asAccessRequest =>
      $base.as((v, t, t2) => _AccessRequestCopyWithImpl<$R, $Out>(v, t, t2));
}

abstract class AccessRequestCopyWith<$R, $In extends AccessRequest, $Out>
    implements ClassCopyWith<$R, $In, $Out> {
  $R call({
    String? id,
    String? path,
    String? shownPath,
    String? reason,
    String? agentId,
    String? callId,
    bool? create,
  });
  AccessRequestCopyWith<$R2, $In, $Out2> $chain<$R2, $Out2>(Then<$Out2, $R2> t);
}

class _AccessRequestCopyWithImpl<$R, $Out>
    extends ClassCopyWithBase<$R, AccessRequest, $Out>
    implements AccessRequestCopyWith<$R, AccessRequest, $Out> {
  _AccessRequestCopyWithImpl(super.value, super.then, super.then2);

  @override
  late final ClassMapperBase<AccessRequest> $mapper =
      AccessRequestMapper.ensureInitialized();
  @override
  $R call({
    String? id,
    String? path,
    String? shownPath,
    String? reason,
    String? agentId,
    Object? callId = $none,
    bool? create,
  }) => $apply(
    FieldCopyWithData({
      if (id != null) #id: id,
      if (path != null) #path: path,
      if (shownPath != null) #shownPath: shownPath,
      if (reason != null) #reason: reason,
      if (agentId != null) #agentId: agentId,
      if (callId != $none) #callId: callId,
      if (create != null) #create: create,
    }),
  );
  @override
  AccessRequest $make(CopyWithData data) => AccessRequest(
    id: data.get(#id, or: $value.id),
    path: data.get(#path, or: $value.path),
    shownPath: data.get(#shownPath, or: $value.shownPath),
    reason: data.get(#reason, or: $value.reason),
    agentId: data.get(#agentId, or: $value.agentId),
    callId: data.get(#callId, or: $value.callId),
    create: data.get(#create, or: $value.create),
  );

  @override
  AccessRequestCopyWith<$R2, AccessRequest, $Out2> $chain<$R2, $Out2>(
    Then<$Out2, $R2> t,
  ) => _AccessRequestCopyWithImpl<$R2, $Out2>($value, $cast, t);
}

