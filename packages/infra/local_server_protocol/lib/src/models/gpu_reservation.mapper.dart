// coverage:ignore-file
// GENERATED CODE - DO NOT MODIFY BY HAND
// dart format off
// ignore_for_file: type=lint
// ignore_for_file: invalid_use_of_protected_member
// ignore_for_file: unused_element, unnecessary_cast, override_on_non_overriding_member
// ignore_for_file: strict_raw_type, inference_failure_on_untyped_parameter

part of 'gpu_reservation.dart';

class GpuBlockMapper extends ClassMapperBase<GpuBlock> {
  GpuBlockMapper._();

  static GpuBlockMapper? _instance;
  static GpuBlockMapper ensureInitialized() {
    if (_instance == null) {
      MapperContainer.globals.use(_instance = GpuBlockMapper._());
      GpuStateUnreadableMapper.ensureInitialized();
      GpuHoldMapper.ensureInitialized();
    }
    return _instance!;
  }

  @override
  final String id = 'GpuBlock';

  @override
  final MappableFields<GpuBlock> fields = const {};

  static GpuBlock _instantiate(DecodingData data) {
    throw MapperException.missingSubclass(
      'GpuBlock',
      'state',
      '${data.value['state']}',
    );
  }

  @override
  final Function instantiate = _instantiate;

  static GpuBlock fromMap(Map<String, dynamic> map) {
    return ensureInitialized().decodeMap<GpuBlock>(map);
  }

  static GpuBlock fromJson(String json) {
    return ensureInitialized().decodeJson<GpuBlock>(json);
  }
}

mixin GpuBlockMappable {
  String toJson();
  Map<String, dynamic> toMap();
  GpuBlockCopyWith<GpuBlock, GpuBlock, GpuBlock> get copyWith;
}

abstract class GpuBlockCopyWith<$R, $In extends GpuBlock, $Out>
    implements ClassCopyWith<$R, $In, $Out> {
  $R call();
  GpuBlockCopyWith<$R2, $In, $Out2> $chain<$R2, $Out2>(Then<$Out2, $R2> t);
}

class GpuStateUnreadableMapper extends SubClassMapperBase<GpuStateUnreadable> {
  GpuStateUnreadableMapper._();

  static GpuStateUnreadableMapper? _instance;
  static GpuStateUnreadableMapper ensureInitialized() {
    if (_instance == null) {
      MapperContainer.globals.use(_instance = GpuStateUnreadableMapper._());
      GpuBlockMapper.ensureInitialized().addSubMapper(_instance!);
    }
    return _instance!;
  }

  @override
  final String id = 'GpuStateUnreadable';

  static String _$message(GpuStateUnreadable v) => v.message;
  static const Field<GpuStateUnreadable, String> _f$message = Field(
    'message',
    _$message,
  );

  @override
  final MappableFields<GpuStateUnreadable> fields = const {
    #message: _f$message,
  };

  @override
  final String discriminatorKey = 'state';
  @override
  final dynamic discriminatorValue = 'unreadable';
  @override
  late final ClassMapperBase superMapper = GpuBlockMapper.ensureInitialized();

  static GpuStateUnreadable _instantiate(DecodingData data) {
    return GpuStateUnreadable(data.dec(_f$message));
  }

  @override
  final Function instantiate = _instantiate;

  static GpuStateUnreadable fromMap(Map<String, dynamic> map) {
    return ensureInitialized().decodeMap<GpuStateUnreadable>(map);
  }

  static GpuStateUnreadable fromJson(String json) {
    return ensureInitialized().decodeJson<GpuStateUnreadable>(json);
  }
}

mixin GpuStateUnreadableMappable {
  String toJson() {
    return GpuStateUnreadableMapper.ensureInitialized()
        .encodeJson<GpuStateUnreadable>(this as GpuStateUnreadable);
  }

  Map<String, dynamic> toMap() {
    return GpuStateUnreadableMapper.ensureInitialized()
        .encodeMap<GpuStateUnreadable>(this as GpuStateUnreadable);
  }

  GpuStateUnreadableCopyWith<
    GpuStateUnreadable,
    GpuStateUnreadable,
    GpuStateUnreadable
  >
  get copyWith =>
      _GpuStateUnreadableCopyWithImpl<GpuStateUnreadable, GpuStateUnreadable>(
        this as GpuStateUnreadable,
        $identity,
        $identity,
      );
  @override
  String toString() {
    return GpuStateUnreadableMapper.ensureInitialized().stringifyValue(
      this as GpuStateUnreadable,
    );
  }

  @override
  bool operator ==(Object other) {
    return GpuStateUnreadableMapper.ensureInitialized().equalsValue(
      this as GpuStateUnreadable,
      other,
    );
  }

  @override
  int get hashCode {
    return GpuStateUnreadableMapper.ensureInitialized().hashValue(
      this as GpuStateUnreadable,
    );
  }
}

extension GpuStateUnreadableValueCopy<$R, $Out>
    on ObjectCopyWith<$R, GpuStateUnreadable, $Out> {
  GpuStateUnreadableCopyWith<$R, GpuStateUnreadable, $Out>
  get $asGpuStateUnreadable => $base.as(
    (v, t, t2) => _GpuStateUnreadableCopyWithImpl<$R, $Out>(v, t, t2),
  );
}

abstract class GpuStateUnreadableCopyWith<
  $R,
  $In extends GpuStateUnreadable,
  $Out
>
    implements GpuBlockCopyWith<$R, $In, $Out> {
  @override
  $R call({String? message});
  GpuStateUnreadableCopyWith<$R2, $In, $Out2> $chain<$R2, $Out2>(
    Then<$Out2, $R2> t,
  );
}

class _GpuStateUnreadableCopyWithImpl<$R, $Out>
    extends ClassCopyWithBase<$R, GpuStateUnreadable, $Out>
    implements GpuStateUnreadableCopyWith<$R, GpuStateUnreadable, $Out> {
  _GpuStateUnreadableCopyWithImpl(super.value, super.then, super.then2);

  @override
  late final ClassMapperBase<GpuStateUnreadable> $mapper =
      GpuStateUnreadableMapper.ensureInitialized();
  @override
  $R call({String? message}) =>
      $apply(FieldCopyWithData({if (message != null) #message: message}));
  @override
  GpuStateUnreadable $make(CopyWithData data) =>
      GpuStateUnreadable(data.get(#message, or: $value.message));

  @override
  GpuStateUnreadableCopyWith<$R2, GpuStateUnreadable, $Out2> $chain<$R2, $Out2>(
    Then<$Out2, $R2> t,
  ) => _GpuStateUnreadableCopyWithImpl<$R2, $Out2>($value, $cast, t);
}

class GpuHoldMapper extends SubClassMapperBase<GpuHold> {
  GpuHoldMapper._();

  static GpuHoldMapper? _instance;
  static GpuHoldMapper ensureInitialized() {
    if (_instance == null) {
      MapperContainer.globals.use(_instance = GpuHoldMapper._());
      GpuBlockMapper.ensureInitialized().addSubMapper(_instance!);
      ToolCallIdentityMapper.ensureInitialized();
    }
    return _instance!;
  }

  @override
  final String id = 'GpuHold';

  static String _$token(GpuHold v) => v.token;
  static const Field<GpuHold, String> _f$token = Field('token', _$token);
  static ToolCallIdentity? _$identity(GpuHold v) => v.identity;
  static const Field<GpuHold, ToolCallIdentity> _f$identity = Field(
    'identity',
    _$identity,
    opt: true,
  );

  @override
  final MappableFields<GpuHold> fields = const {
    #token: _f$token,
    #identity: _f$identity,
  };

  @override
  final String discriminatorKey = 'state';
  @override
  final dynamic discriminatorValue = 'reserved';
  @override
  late final ClassMapperBase superMapper = GpuBlockMapper.ensureInitialized();

  static GpuHold _instantiate(DecodingData data) {
    return GpuHold(token: data.dec(_f$token), identity: data.dec(_f$identity));
  }

  @override
  final Function instantiate = _instantiate;

  static GpuHold fromMap(Map<String, dynamic> map) {
    return ensureInitialized().decodeMap<GpuHold>(map);
  }

  static GpuHold fromJson(String json) {
    return ensureInitialized().decodeJson<GpuHold>(json);
  }
}

mixin GpuHoldMappable {
  String toJson() {
    return GpuHoldMapper.ensureInitialized().encodeJson<GpuHold>(
      this as GpuHold,
    );
  }

  Map<String, dynamic> toMap() {
    return GpuHoldMapper.ensureInitialized().encodeMap<GpuHold>(
      this as GpuHold,
    );
  }

  GpuHoldCopyWith<GpuHold, GpuHold, GpuHold> get copyWith =>
      _GpuHoldCopyWithImpl<GpuHold, GpuHold>(
        this as GpuHold,
        $identity,
        $identity,
      );
  @override
  String toString() {
    return GpuHoldMapper.ensureInitialized().stringifyValue(this as GpuHold);
  }

  @override
  bool operator ==(Object other) {
    return GpuHoldMapper.ensureInitialized().equalsValue(
      this as GpuHold,
      other,
    );
  }

  @override
  int get hashCode {
    return GpuHoldMapper.ensureInitialized().hashValue(this as GpuHold);
  }
}

extension GpuHoldValueCopy<$R, $Out> on ObjectCopyWith<$R, GpuHold, $Out> {
  GpuHoldCopyWith<$R, GpuHold, $Out> get $asGpuHold =>
      $base.as((v, t, t2) => _GpuHoldCopyWithImpl<$R, $Out>(v, t, t2));
}

abstract class GpuHoldCopyWith<$R, $In extends GpuHold, $Out>
    implements GpuBlockCopyWith<$R, $In, $Out> {
  ToolCallIdentityCopyWith<$R, ToolCallIdentity, ToolCallIdentity>?
  get identity;
  @override
  $R call({String? token, ToolCallIdentity? identity});
  GpuHoldCopyWith<$R2, $In, $Out2> $chain<$R2, $Out2>(Then<$Out2, $R2> t);
}

class _GpuHoldCopyWithImpl<$R, $Out>
    extends ClassCopyWithBase<$R, GpuHold, $Out>
    implements GpuHoldCopyWith<$R, GpuHold, $Out> {
  _GpuHoldCopyWithImpl(super.value, super.then, super.then2);

  @override
  late final ClassMapperBase<GpuHold> $mapper =
      GpuHoldMapper.ensureInitialized();
  @override
  ToolCallIdentityCopyWith<$R, ToolCallIdentity, ToolCallIdentity>?
  get identity => $value.identity?.copyWith.$chain((v) => call(identity: v));
  @override
  $R call({String? token, Object? identity = $none}) => $apply(
    FieldCopyWithData({
      if (token != null) #token: token,
      if (identity != $none) #identity: identity,
    }),
  );
  @override
  GpuHold $make(CopyWithData data) => GpuHold(
    token: data.get(#token, or: $value.token),
    identity: data.get(#identity, or: $value.identity),
  );

  @override
  GpuHoldCopyWith<$R2, GpuHold, $Out2> $chain<$R2, $Out2>(Then<$Out2, $R2> t) =>
      _GpuHoldCopyWithImpl<$R2, $Out2>($value, $cast, t);
}

class GpuCommandMapper extends ClassMapperBase<GpuCommand> {
  GpuCommandMapper._();

  static GpuCommandMapper? _instance;
  static GpuCommandMapper ensureInitialized() {
    if (_instance == null) {
      MapperContainer.globals.use(_instance = GpuCommandMapper._());
      ReserveGpuMapper.ensureInitialized();
      BindGpuCallMapper.ensureInitialized();
      ReleaseGpuCallMapper.ensureInitialized();
      RecoverGpuMapper.ensureInitialized();
      ReturnGpuMapper.ensureInitialized();
    }
    return _instance!;
  }

  @override
  final String id = 'GpuCommand';

  static int _$id(GpuCommand v) => v.id;
  static const Field<GpuCommand, int> _f$id = Field('id', _$id);

  @override
  final MappableFields<GpuCommand> fields = const {#id: _f$id};

  static GpuCommand _instantiate(DecodingData data) {
    throw MapperException.missingSubclass(
      'GpuCommand',
      'action',
      '${data.value['action']}',
    );
  }

  @override
  final Function instantiate = _instantiate;

  static GpuCommand fromMap(Map<String, dynamic> map) {
    return ensureInitialized().decodeMap<GpuCommand>(map);
  }

  static GpuCommand fromJson(String json) {
    return ensureInitialized().decodeJson<GpuCommand>(json);
  }
}

mixin GpuCommandMappable {
  String toJson();
  Map<String, dynamic> toMap();
  GpuCommandCopyWith<GpuCommand, GpuCommand, GpuCommand> get copyWith;
}

abstract class GpuCommandCopyWith<$R, $In extends GpuCommand, $Out>
    implements ClassCopyWith<$R, $In, $Out> {
  $R call({int? id});
  GpuCommandCopyWith<$R2, $In, $Out2> $chain<$R2, $Out2>(Then<$Out2, $R2> t);
}

class ReserveGpuMapper extends SubClassMapperBase<ReserveGpu> {
  ReserveGpuMapper._();

  static ReserveGpuMapper? _instance;
  static ReserveGpuMapper ensureInitialized() {
    if (_instance == null) {
      MapperContainer.globals.use(_instance = ReserveGpuMapper._());
      GpuCommandMapper.ensureInitialized().addSubMapper(_instance!);
    }
    return _instance!;
  }

  @override
  final String id = 'ReserveGpu';

  static int _$id(ReserveGpu v) => v.id;
  static const Field<ReserveGpu, int> _f$id = Field('id', _$id);
  static int _$maxSnapshotBytes(ReserveGpu v) => v.maxSnapshotBytes;
  static const Field<ReserveGpu, int> _f$maxSnapshotBytes = Field(
    'maxSnapshotBytes',
    _$maxSnapshotBytes,
    key: r'max_snapshot_bytes',
  );

  @override
  final MappableFields<ReserveGpu> fields = const {
    #id: _f$id,
    #maxSnapshotBytes: _f$maxSnapshotBytes,
  };

  @override
  final String discriminatorKey = 'action';
  @override
  final dynamic discriminatorValue = 'reserve';
  @override
  late final ClassMapperBase superMapper = GpuCommandMapper.ensureInitialized();

  static ReserveGpu _instantiate(DecodingData data) {
    return ReserveGpu(
      id: data.dec(_f$id),
      maxSnapshotBytes: data.dec(_f$maxSnapshotBytes),
    );
  }

  @override
  final Function instantiate = _instantiate;

  static ReserveGpu fromMap(Map<String, dynamic> map) {
    return ensureInitialized().decodeMap<ReserveGpu>(map);
  }

  static ReserveGpu fromJson(String json) {
    return ensureInitialized().decodeJson<ReserveGpu>(json);
  }
}

mixin ReserveGpuMappable {
  String toJson() {
    return ReserveGpuMapper.ensureInitialized().encodeJson<ReserveGpu>(
      this as ReserveGpu,
    );
  }

  Map<String, dynamic> toMap() {
    return ReserveGpuMapper.ensureInitialized().encodeMap<ReserveGpu>(
      this as ReserveGpu,
    );
  }

  ReserveGpuCopyWith<ReserveGpu, ReserveGpu, ReserveGpu> get copyWith =>
      _ReserveGpuCopyWithImpl<ReserveGpu, ReserveGpu>(
        this as ReserveGpu,
        $identity,
        $identity,
      );
  @override
  String toString() {
    return ReserveGpuMapper.ensureInitialized().stringifyValue(
      this as ReserveGpu,
    );
  }

  @override
  bool operator ==(Object other) {
    return ReserveGpuMapper.ensureInitialized().equalsValue(
      this as ReserveGpu,
      other,
    );
  }

  @override
  int get hashCode {
    return ReserveGpuMapper.ensureInitialized().hashValue(this as ReserveGpu);
  }
}

extension ReserveGpuValueCopy<$R, $Out>
    on ObjectCopyWith<$R, ReserveGpu, $Out> {
  ReserveGpuCopyWith<$R, ReserveGpu, $Out> get $asReserveGpu =>
      $base.as((v, t, t2) => _ReserveGpuCopyWithImpl<$R, $Out>(v, t, t2));
}

abstract class ReserveGpuCopyWith<$R, $In extends ReserveGpu, $Out>
    implements GpuCommandCopyWith<$R, $In, $Out> {
  @override
  $R call({int? id, int? maxSnapshotBytes});
  ReserveGpuCopyWith<$R2, $In, $Out2> $chain<$R2, $Out2>(Then<$Out2, $R2> t);
}

class _ReserveGpuCopyWithImpl<$R, $Out>
    extends ClassCopyWithBase<$R, ReserveGpu, $Out>
    implements ReserveGpuCopyWith<$R, ReserveGpu, $Out> {
  _ReserveGpuCopyWithImpl(super.value, super.then, super.then2);

  @override
  late final ClassMapperBase<ReserveGpu> $mapper =
      ReserveGpuMapper.ensureInitialized();
  @override
  $R call({int? id, int? maxSnapshotBytes}) => $apply(
    FieldCopyWithData({
      if (id != null) #id: id,
      if (maxSnapshotBytes != null) #maxSnapshotBytes: maxSnapshotBytes,
    }),
  );
  @override
  ReserveGpu $make(CopyWithData data) => ReserveGpu(
    id: data.get(#id, or: $value.id),
    maxSnapshotBytes: data.get(#maxSnapshotBytes, or: $value.maxSnapshotBytes),
  );

  @override
  ReserveGpuCopyWith<$R2, ReserveGpu, $Out2> $chain<$R2, $Out2>(
    Then<$Out2, $R2> t,
  ) => _ReserveGpuCopyWithImpl<$R2, $Out2>($value, $cast, t);
}

class BindGpuCallMapper extends SubClassMapperBase<BindGpuCall> {
  BindGpuCallMapper._();

  static BindGpuCallMapper? _instance;
  static BindGpuCallMapper ensureInitialized() {
    if (_instance == null) {
      MapperContainer.globals.use(_instance = BindGpuCallMapper._());
      GpuCommandMapper.ensureInitialized().addSubMapper(_instance!);
      ToolCallIdentityMapper.ensureInitialized();
    }
    return _instance!;
  }

  @override
  final String id = 'BindGpuCall';

  static int _$id(BindGpuCall v) => v.id;
  static const Field<BindGpuCall, int> _f$id = Field('id', _$id);
  static ToolCallIdentity _$identity(BindGpuCall v) => v.identity;
  static const Field<BindGpuCall, ToolCallIdentity> _f$identity = Field(
    'identity',
    _$identity,
  );

  @override
  final MappableFields<BindGpuCall> fields = const {
    #id: _f$id,
    #identity: _f$identity,
  };

  @override
  final String discriminatorKey = 'action';
  @override
  final dynamic discriminatorValue = 'bind';
  @override
  late final ClassMapperBase superMapper = GpuCommandMapper.ensureInitialized();

  static BindGpuCall _instantiate(DecodingData data) {
    return BindGpuCall(id: data.dec(_f$id), identity: data.dec(_f$identity));
  }

  @override
  final Function instantiate = _instantiate;

  static BindGpuCall fromMap(Map<String, dynamic> map) {
    return ensureInitialized().decodeMap<BindGpuCall>(map);
  }

  static BindGpuCall fromJson(String json) {
    return ensureInitialized().decodeJson<BindGpuCall>(json);
  }
}

mixin BindGpuCallMappable {
  String toJson() {
    return BindGpuCallMapper.ensureInitialized().encodeJson<BindGpuCall>(
      this as BindGpuCall,
    );
  }

  Map<String, dynamic> toMap() {
    return BindGpuCallMapper.ensureInitialized().encodeMap<BindGpuCall>(
      this as BindGpuCall,
    );
  }

  BindGpuCallCopyWith<BindGpuCall, BindGpuCall, BindGpuCall> get copyWith =>
      _BindGpuCallCopyWithImpl<BindGpuCall, BindGpuCall>(
        this as BindGpuCall,
        $identity,
        $identity,
      );
  @override
  String toString() {
    return BindGpuCallMapper.ensureInitialized().stringifyValue(
      this as BindGpuCall,
    );
  }

  @override
  bool operator ==(Object other) {
    return BindGpuCallMapper.ensureInitialized().equalsValue(
      this as BindGpuCall,
      other,
    );
  }

  @override
  int get hashCode {
    return BindGpuCallMapper.ensureInitialized().hashValue(this as BindGpuCall);
  }
}

extension BindGpuCallValueCopy<$R, $Out>
    on ObjectCopyWith<$R, BindGpuCall, $Out> {
  BindGpuCallCopyWith<$R, BindGpuCall, $Out> get $asBindGpuCall =>
      $base.as((v, t, t2) => _BindGpuCallCopyWithImpl<$R, $Out>(v, t, t2));
}

abstract class BindGpuCallCopyWith<$R, $In extends BindGpuCall, $Out>
    implements GpuCommandCopyWith<$R, $In, $Out> {
  ToolCallIdentityCopyWith<$R, ToolCallIdentity, ToolCallIdentity> get identity;
  @override
  $R call({int? id, ToolCallIdentity? identity});
  BindGpuCallCopyWith<$R2, $In, $Out2> $chain<$R2, $Out2>(Then<$Out2, $R2> t);
}

class _BindGpuCallCopyWithImpl<$R, $Out>
    extends ClassCopyWithBase<$R, BindGpuCall, $Out>
    implements BindGpuCallCopyWith<$R, BindGpuCall, $Out> {
  _BindGpuCallCopyWithImpl(super.value, super.then, super.then2);

  @override
  late final ClassMapperBase<BindGpuCall> $mapper =
      BindGpuCallMapper.ensureInitialized();
  @override
  ToolCallIdentityCopyWith<$R, ToolCallIdentity, ToolCallIdentity>
  get identity => $value.identity.copyWith.$chain((v) => call(identity: v));
  @override
  $R call({int? id, ToolCallIdentity? identity}) => $apply(
    FieldCopyWithData({
      if (id != null) #id: id,
      if (identity != null) #identity: identity,
    }),
  );
  @override
  BindGpuCall $make(CopyWithData data) => BindGpuCall(
    id: data.get(#id, or: $value.id),
    identity: data.get(#identity, or: $value.identity),
  );

  @override
  BindGpuCallCopyWith<$R2, BindGpuCall, $Out2> $chain<$R2, $Out2>(
    Then<$Out2, $R2> t,
  ) => _BindGpuCallCopyWithImpl<$R2, $Out2>($value, $cast, t);
}

class ReleaseGpuCallMapper extends SubClassMapperBase<ReleaseGpuCall> {
  ReleaseGpuCallMapper._();

  static ReleaseGpuCallMapper? _instance;
  static ReleaseGpuCallMapper ensureInitialized() {
    if (_instance == null) {
      MapperContainer.globals.use(_instance = ReleaseGpuCallMapper._());
      GpuCommandMapper.ensureInitialized().addSubMapper(_instance!);
      ToolCallIdentityMapper.ensureInitialized();
    }
    return _instance!;
  }

  @override
  final String id = 'ReleaseGpuCall';

  static int _$id(ReleaseGpuCall v) => v.id;
  static const Field<ReleaseGpuCall, int> _f$id = Field('id', _$id);
  static ToolCallIdentity _$identity(ReleaseGpuCall v) => v.identity;
  static const Field<ReleaseGpuCall, ToolCallIdentity> _f$identity = Field(
    'identity',
    _$identity,
  );

  @override
  final MappableFields<ReleaseGpuCall> fields = const {
    #id: _f$id,
    #identity: _f$identity,
  };

  @override
  final String discriminatorKey = 'action';
  @override
  final dynamic discriminatorValue = 'release';
  @override
  late final ClassMapperBase superMapper = GpuCommandMapper.ensureInitialized();

  static ReleaseGpuCall _instantiate(DecodingData data) {
    return ReleaseGpuCall(id: data.dec(_f$id), identity: data.dec(_f$identity));
  }

  @override
  final Function instantiate = _instantiate;

  static ReleaseGpuCall fromMap(Map<String, dynamic> map) {
    return ensureInitialized().decodeMap<ReleaseGpuCall>(map);
  }

  static ReleaseGpuCall fromJson(String json) {
    return ensureInitialized().decodeJson<ReleaseGpuCall>(json);
  }
}

mixin ReleaseGpuCallMappable {
  String toJson() {
    return ReleaseGpuCallMapper.ensureInitialized().encodeJson<ReleaseGpuCall>(
      this as ReleaseGpuCall,
    );
  }

  Map<String, dynamic> toMap() {
    return ReleaseGpuCallMapper.ensureInitialized().encodeMap<ReleaseGpuCall>(
      this as ReleaseGpuCall,
    );
  }

  ReleaseGpuCallCopyWith<ReleaseGpuCall, ReleaseGpuCall, ReleaseGpuCall>
  get copyWith => _ReleaseGpuCallCopyWithImpl<ReleaseGpuCall, ReleaseGpuCall>(
    this as ReleaseGpuCall,
    $identity,
    $identity,
  );
  @override
  String toString() {
    return ReleaseGpuCallMapper.ensureInitialized().stringifyValue(
      this as ReleaseGpuCall,
    );
  }

  @override
  bool operator ==(Object other) {
    return ReleaseGpuCallMapper.ensureInitialized().equalsValue(
      this as ReleaseGpuCall,
      other,
    );
  }

  @override
  int get hashCode {
    return ReleaseGpuCallMapper.ensureInitialized().hashValue(
      this as ReleaseGpuCall,
    );
  }
}

extension ReleaseGpuCallValueCopy<$R, $Out>
    on ObjectCopyWith<$R, ReleaseGpuCall, $Out> {
  ReleaseGpuCallCopyWith<$R, ReleaseGpuCall, $Out> get $asReleaseGpuCall =>
      $base.as((v, t, t2) => _ReleaseGpuCallCopyWithImpl<$R, $Out>(v, t, t2));
}

abstract class ReleaseGpuCallCopyWith<$R, $In extends ReleaseGpuCall, $Out>
    implements GpuCommandCopyWith<$R, $In, $Out> {
  ToolCallIdentityCopyWith<$R, ToolCallIdentity, ToolCallIdentity> get identity;
  @override
  $R call({int? id, ToolCallIdentity? identity});
  ReleaseGpuCallCopyWith<$R2, $In, $Out2> $chain<$R2, $Out2>(
    Then<$Out2, $R2> t,
  );
}

class _ReleaseGpuCallCopyWithImpl<$R, $Out>
    extends ClassCopyWithBase<$R, ReleaseGpuCall, $Out>
    implements ReleaseGpuCallCopyWith<$R, ReleaseGpuCall, $Out> {
  _ReleaseGpuCallCopyWithImpl(super.value, super.then, super.then2);

  @override
  late final ClassMapperBase<ReleaseGpuCall> $mapper =
      ReleaseGpuCallMapper.ensureInitialized();
  @override
  ToolCallIdentityCopyWith<$R, ToolCallIdentity, ToolCallIdentity>
  get identity => $value.identity.copyWith.$chain((v) => call(identity: v));
  @override
  $R call({int? id, ToolCallIdentity? identity}) => $apply(
    FieldCopyWithData({
      if (id != null) #id: id,
      if (identity != null) #identity: identity,
    }),
  );
  @override
  ReleaseGpuCall $make(CopyWithData data) => ReleaseGpuCall(
    id: data.get(#id, or: $value.id),
    identity: data.get(#identity, or: $value.identity),
  );

  @override
  ReleaseGpuCallCopyWith<$R2, ReleaseGpuCall, $Out2> $chain<$R2, $Out2>(
    Then<$Out2, $R2> t,
  ) => _ReleaseGpuCallCopyWithImpl<$R2, $Out2>($value, $cast, t);
}

class RecoverGpuMapper extends SubClassMapperBase<RecoverGpu> {
  RecoverGpuMapper._();

  static RecoverGpuMapper? _instance;
  static RecoverGpuMapper ensureInitialized() {
    if (_instance == null) {
      MapperContainer.globals.use(_instance = RecoverGpuMapper._());
      GpuCommandMapper.ensureInitialized().addSubMapper(_instance!);
    }
    return _instance!;
  }

  @override
  final String id = 'RecoverGpu';

  static int _$id(RecoverGpu v) => v.id;
  static const Field<RecoverGpu, int> _f$id = Field('id', _$id);
  static String _$token(RecoverGpu v) => v.token;
  static const Field<RecoverGpu, String> _f$token = Field('token', _$token);

  @override
  final MappableFields<RecoverGpu> fields = const {
    #id: _f$id,
    #token: _f$token,
  };

  @override
  final String discriminatorKey = 'action';
  @override
  final dynamic discriminatorValue = 'recover';
  @override
  late final ClassMapperBase superMapper = GpuCommandMapper.ensureInitialized();

  static RecoverGpu _instantiate(DecodingData data) {
    return RecoverGpu(id: data.dec(_f$id), token: data.dec(_f$token));
  }

  @override
  final Function instantiate = _instantiate;

  static RecoverGpu fromMap(Map<String, dynamic> map) {
    return ensureInitialized().decodeMap<RecoverGpu>(map);
  }

  static RecoverGpu fromJson(String json) {
    return ensureInitialized().decodeJson<RecoverGpu>(json);
  }
}

mixin RecoverGpuMappable {
  String toJson() {
    return RecoverGpuMapper.ensureInitialized().encodeJson<RecoverGpu>(
      this as RecoverGpu,
    );
  }

  Map<String, dynamic> toMap() {
    return RecoverGpuMapper.ensureInitialized().encodeMap<RecoverGpu>(
      this as RecoverGpu,
    );
  }

  RecoverGpuCopyWith<RecoverGpu, RecoverGpu, RecoverGpu> get copyWith =>
      _RecoverGpuCopyWithImpl<RecoverGpu, RecoverGpu>(
        this as RecoverGpu,
        $identity,
        $identity,
      );
  @override
  String toString() {
    return RecoverGpuMapper.ensureInitialized().stringifyValue(
      this as RecoverGpu,
    );
  }

  @override
  bool operator ==(Object other) {
    return RecoverGpuMapper.ensureInitialized().equalsValue(
      this as RecoverGpu,
      other,
    );
  }

  @override
  int get hashCode {
    return RecoverGpuMapper.ensureInitialized().hashValue(this as RecoverGpu);
  }
}

extension RecoverGpuValueCopy<$R, $Out>
    on ObjectCopyWith<$R, RecoverGpu, $Out> {
  RecoverGpuCopyWith<$R, RecoverGpu, $Out> get $asRecoverGpu =>
      $base.as((v, t, t2) => _RecoverGpuCopyWithImpl<$R, $Out>(v, t, t2));
}

abstract class RecoverGpuCopyWith<$R, $In extends RecoverGpu, $Out>
    implements GpuCommandCopyWith<$R, $In, $Out> {
  @override
  $R call({int? id, String? token});
  RecoverGpuCopyWith<$R2, $In, $Out2> $chain<$R2, $Out2>(Then<$Out2, $R2> t);
}

class _RecoverGpuCopyWithImpl<$R, $Out>
    extends ClassCopyWithBase<$R, RecoverGpu, $Out>
    implements RecoverGpuCopyWith<$R, RecoverGpu, $Out> {
  _RecoverGpuCopyWithImpl(super.value, super.then, super.then2);

  @override
  late final ClassMapperBase<RecoverGpu> $mapper =
      RecoverGpuMapper.ensureInitialized();
  @override
  $R call({int? id, String? token}) => $apply(
    FieldCopyWithData({
      if (id != null) #id: id,
      if (token != null) #token: token,
    }),
  );
  @override
  RecoverGpu $make(CopyWithData data) => RecoverGpu(
    id: data.get(#id, or: $value.id),
    token: data.get(#token, or: $value.token),
  );

  @override
  RecoverGpuCopyWith<$R2, RecoverGpu, $Out2> $chain<$R2, $Out2>(
    Then<$Out2, $R2> t,
  ) => _RecoverGpuCopyWithImpl<$R2, $Out2>($value, $cast, t);
}

class ReturnGpuMapper extends SubClassMapperBase<ReturnGpu> {
  ReturnGpuMapper._();

  static ReturnGpuMapper? _instance;
  static ReturnGpuMapper ensureInitialized() {
    if (_instance == null) {
      MapperContainer.globals.use(_instance = ReturnGpuMapper._());
      GpuCommandMapper.ensureInitialized().addSubMapper(_instance!);
    }
    return _instance!;
  }

  @override
  final String id = 'ReturnGpu';

  static int _$id(ReturnGpu v) => v.id;
  static const Field<ReturnGpu, int> _f$id = Field('id', _$id);
  static bool _$confirmed(ReturnGpu v) => v.confirmed;
  static const Field<ReturnGpu, bool> _f$confirmed = Field(
    'confirmed',
    _$confirmed,
    opt: true,
    def: true,
  );

  @override
  final MappableFields<ReturnGpu> fields = const {
    #id: _f$id,
    #confirmed: _f$confirmed,
  };

  @override
  final String discriminatorKey = 'action';
  @override
  final dynamic discriminatorValue = 'return';
  @override
  late final ClassMapperBase superMapper = GpuCommandMapper.ensureInitialized();

  static ReturnGpu _instantiate(DecodingData data) {
    return ReturnGpu(id: data.dec(_f$id), confirmed: data.dec(_f$confirmed));
  }

  @override
  final Function instantiate = _instantiate;

  static ReturnGpu fromMap(Map<String, dynamic> map) {
    return ensureInitialized().decodeMap<ReturnGpu>(map);
  }

  static ReturnGpu fromJson(String json) {
    return ensureInitialized().decodeJson<ReturnGpu>(json);
  }
}

mixin ReturnGpuMappable {
  String toJson() {
    return ReturnGpuMapper.ensureInitialized().encodeJson<ReturnGpu>(
      this as ReturnGpu,
    );
  }

  Map<String, dynamic> toMap() {
    return ReturnGpuMapper.ensureInitialized().encodeMap<ReturnGpu>(
      this as ReturnGpu,
    );
  }

  ReturnGpuCopyWith<ReturnGpu, ReturnGpu, ReturnGpu> get copyWith =>
      _ReturnGpuCopyWithImpl<ReturnGpu, ReturnGpu>(
        this as ReturnGpu,
        $identity,
        $identity,
      );
  @override
  String toString() {
    return ReturnGpuMapper.ensureInitialized().stringifyValue(
      this as ReturnGpu,
    );
  }

  @override
  bool operator ==(Object other) {
    return ReturnGpuMapper.ensureInitialized().equalsValue(
      this as ReturnGpu,
      other,
    );
  }

  @override
  int get hashCode {
    return ReturnGpuMapper.ensureInitialized().hashValue(this as ReturnGpu);
  }
}

extension ReturnGpuValueCopy<$R, $Out> on ObjectCopyWith<$R, ReturnGpu, $Out> {
  ReturnGpuCopyWith<$R, ReturnGpu, $Out> get $asReturnGpu =>
      $base.as((v, t, t2) => _ReturnGpuCopyWithImpl<$R, $Out>(v, t, t2));
}

abstract class ReturnGpuCopyWith<$R, $In extends ReturnGpu, $Out>
    implements GpuCommandCopyWith<$R, $In, $Out> {
  @override
  $R call({int? id, bool? confirmed});
  ReturnGpuCopyWith<$R2, $In, $Out2> $chain<$R2, $Out2>(Then<$Out2, $R2> t);
}

class _ReturnGpuCopyWithImpl<$R, $Out>
    extends ClassCopyWithBase<$R, ReturnGpu, $Out>
    implements ReturnGpuCopyWith<$R, ReturnGpu, $Out> {
  _ReturnGpuCopyWithImpl(super.value, super.then, super.then2);

  @override
  late final ClassMapperBase<ReturnGpu> $mapper =
      ReturnGpuMapper.ensureInitialized();
  @override
  $R call({int? id, bool? confirmed}) => $apply(
    FieldCopyWithData({
      if (id != null) #id: id,
      if (confirmed != null) #confirmed: confirmed,
    }),
  );
  @override
  ReturnGpu $make(CopyWithData data) => ReturnGpu(
    id: data.get(#id, or: $value.id),
    confirmed: data.get(#confirmed, or: $value.confirmed),
  );

  @override
  ReturnGpuCopyWith<$R2, ReturnGpu, $Out2> $chain<$R2, $Out2>(
    Then<$Out2, $R2> t,
  ) => _ReturnGpuCopyWithImpl<$R2, $Out2>($value, $cast, t);
}

class GpuReplyMapper extends ClassMapperBase<GpuReply> {
  GpuReplyMapper._();

  static GpuReplyMapper? _instance;
  static GpuReplyMapper ensureInitialized() {
    if (_instance == null) {
      MapperContainer.globals.use(_instance = GpuReplyMapper._());
      GpuReservedMapper.ensureInitialized();
      GpuReturnedMapper.ensureInitialized();
      GpuRefusedMapper.ensureInitialized();
      GpuRecoveryRequiredMapper.ensureInitialized();
      GpuCallRecordedMapper.ensureInitialized();
    }
    return _instance!;
  }

  @override
  final String id = 'GpuReply';

  static int _$id(GpuReply v) => v.id;
  static const Field<GpuReply, int> _f$id = Field('id', _$id);

  @override
  final MappableFields<GpuReply> fields = const {#id: _f$id};

  static GpuReply _instantiate(DecodingData data) {
    throw MapperException.missingSubclass(
      'GpuReply',
      'result',
      '${data.value['result']}',
    );
  }

  @override
  final Function instantiate = _instantiate;

  static GpuReply fromMap(Map<String, dynamic> map) {
    return ensureInitialized().decodeMap<GpuReply>(map);
  }

  static GpuReply fromJson(String json) {
    return ensureInitialized().decodeJson<GpuReply>(json);
  }
}

mixin GpuReplyMappable {
  String toJson();
  Map<String, dynamic> toMap();
  GpuReplyCopyWith<GpuReply, GpuReply, GpuReply> get copyWith;
}

abstract class GpuReplyCopyWith<$R, $In extends GpuReply, $Out>
    implements ClassCopyWith<$R, $In, $Out> {
  $R call({int? id});
  GpuReplyCopyWith<$R2, $In, $Out2> $chain<$R2, $Out2>(Then<$Out2, $R2> t);
}

class GpuReservedMapper extends SubClassMapperBase<GpuReserved> {
  GpuReservedMapper._();

  static GpuReservedMapper? _instance;
  static GpuReservedMapper ensureInitialized() {
    if (_instance == null) {
      MapperContainer.globals.use(_instance = GpuReservedMapper._());
      GpuReplyMapper.ensureInitialized().addSubMapper(_instance!);
    }
    return _instance!;
  }

  @override
  final String id = 'GpuReserved';

  static int _$id(GpuReserved v) => v.id;
  static const Field<GpuReserved, int> _f$id = Field('id', _$id);
  static int _$snapshotBytes(GpuReserved v) => v.snapshotBytes;
  static const Field<GpuReserved, int> _f$snapshotBytes = Field(
    'snapshotBytes',
    _$snapshotBytes,
    key: r'snapshot_bytes',
  );

  @override
  final MappableFields<GpuReserved> fields = const {
    #id: _f$id,
    #snapshotBytes: _f$snapshotBytes,
  };

  @override
  final String discriminatorKey = 'result';
  @override
  final dynamic discriminatorValue = 'reserved';
  @override
  late final ClassMapperBase superMapper = GpuReplyMapper.ensureInitialized();

  static GpuReserved _instantiate(DecodingData data) {
    return GpuReserved(
      id: data.dec(_f$id),
      snapshotBytes: data.dec(_f$snapshotBytes),
    );
  }

  @override
  final Function instantiate = _instantiate;

  static GpuReserved fromMap(Map<String, dynamic> map) {
    return ensureInitialized().decodeMap<GpuReserved>(map);
  }

  static GpuReserved fromJson(String json) {
    return ensureInitialized().decodeJson<GpuReserved>(json);
  }
}

mixin GpuReservedMappable {
  String toJson() {
    return GpuReservedMapper.ensureInitialized().encodeJson<GpuReserved>(
      this as GpuReserved,
    );
  }

  Map<String, dynamic> toMap() {
    return GpuReservedMapper.ensureInitialized().encodeMap<GpuReserved>(
      this as GpuReserved,
    );
  }

  GpuReservedCopyWith<GpuReserved, GpuReserved, GpuReserved> get copyWith =>
      _GpuReservedCopyWithImpl<GpuReserved, GpuReserved>(
        this as GpuReserved,
        $identity,
        $identity,
      );
  @override
  String toString() {
    return GpuReservedMapper.ensureInitialized().stringifyValue(
      this as GpuReserved,
    );
  }

  @override
  bool operator ==(Object other) {
    return GpuReservedMapper.ensureInitialized().equalsValue(
      this as GpuReserved,
      other,
    );
  }

  @override
  int get hashCode {
    return GpuReservedMapper.ensureInitialized().hashValue(this as GpuReserved);
  }
}

extension GpuReservedValueCopy<$R, $Out>
    on ObjectCopyWith<$R, GpuReserved, $Out> {
  GpuReservedCopyWith<$R, GpuReserved, $Out> get $asGpuReserved =>
      $base.as((v, t, t2) => _GpuReservedCopyWithImpl<$R, $Out>(v, t, t2));
}

abstract class GpuReservedCopyWith<$R, $In extends GpuReserved, $Out>
    implements GpuReplyCopyWith<$R, $In, $Out> {
  @override
  $R call({int? id, int? snapshotBytes});
  GpuReservedCopyWith<$R2, $In, $Out2> $chain<$R2, $Out2>(Then<$Out2, $R2> t);
}

class _GpuReservedCopyWithImpl<$R, $Out>
    extends ClassCopyWithBase<$R, GpuReserved, $Out>
    implements GpuReservedCopyWith<$R, GpuReserved, $Out> {
  _GpuReservedCopyWithImpl(super.value, super.then, super.then2);

  @override
  late final ClassMapperBase<GpuReserved> $mapper =
      GpuReservedMapper.ensureInitialized();
  @override
  $R call({int? id, int? snapshotBytes}) => $apply(
    FieldCopyWithData({
      if (id != null) #id: id,
      if (snapshotBytes != null) #snapshotBytes: snapshotBytes,
    }),
  );
  @override
  GpuReserved $make(CopyWithData data) => GpuReserved(
    id: data.get(#id, or: $value.id),
    snapshotBytes: data.get(#snapshotBytes, or: $value.snapshotBytes),
  );

  @override
  GpuReservedCopyWith<$R2, GpuReserved, $Out2> $chain<$R2, $Out2>(
    Then<$Out2, $R2> t,
  ) => _GpuReservedCopyWithImpl<$R2, $Out2>($value, $cast, t);
}

class GpuReturnedMapper extends SubClassMapperBase<GpuReturned> {
  GpuReturnedMapper._();

  static GpuReturnedMapper? _instance;
  static GpuReturnedMapper ensureInitialized() {
    if (_instance == null) {
      MapperContainer.globals.use(_instance = GpuReturnedMapper._());
      GpuReplyMapper.ensureInitialized().addSubMapper(_instance!);
    }
    return _instance!;
  }

  @override
  final String id = 'GpuReturned';

  static int _$id(GpuReturned v) => v.id;
  static const Field<GpuReturned, int> _f$id = Field('id', _$id);

  @override
  final MappableFields<GpuReturned> fields = const {#id: _f$id};

  @override
  final String discriminatorKey = 'result';
  @override
  final dynamic discriminatorValue = 'returned';
  @override
  late final ClassMapperBase superMapper = GpuReplyMapper.ensureInitialized();

  static GpuReturned _instantiate(DecodingData data) {
    return GpuReturned(id: data.dec(_f$id));
  }

  @override
  final Function instantiate = _instantiate;

  static GpuReturned fromMap(Map<String, dynamic> map) {
    return ensureInitialized().decodeMap<GpuReturned>(map);
  }

  static GpuReturned fromJson(String json) {
    return ensureInitialized().decodeJson<GpuReturned>(json);
  }
}

mixin GpuReturnedMappable {
  String toJson() {
    return GpuReturnedMapper.ensureInitialized().encodeJson<GpuReturned>(
      this as GpuReturned,
    );
  }

  Map<String, dynamic> toMap() {
    return GpuReturnedMapper.ensureInitialized().encodeMap<GpuReturned>(
      this as GpuReturned,
    );
  }

  GpuReturnedCopyWith<GpuReturned, GpuReturned, GpuReturned> get copyWith =>
      _GpuReturnedCopyWithImpl<GpuReturned, GpuReturned>(
        this as GpuReturned,
        $identity,
        $identity,
      );
  @override
  String toString() {
    return GpuReturnedMapper.ensureInitialized().stringifyValue(
      this as GpuReturned,
    );
  }

  @override
  bool operator ==(Object other) {
    return GpuReturnedMapper.ensureInitialized().equalsValue(
      this as GpuReturned,
      other,
    );
  }

  @override
  int get hashCode {
    return GpuReturnedMapper.ensureInitialized().hashValue(this as GpuReturned);
  }
}

extension GpuReturnedValueCopy<$R, $Out>
    on ObjectCopyWith<$R, GpuReturned, $Out> {
  GpuReturnedCopyWith<$R, GpuReturned, $Out> get $asGpuReturned =>
      $base.as((v, t, t2) => _GpuReturnedCopyWithImpl<$R, $Out>(v, t, t2));
}

abstract class GpuReturnedCopyWith<$R, $In extends GpuReturned, $Out>
    implements GpuReplyCopyWith<$R, $In, $Out> {
  @override
  $R call({int? id});
  GpuReturnedCopyWith<$R2, $In, $Out2> $chain<$R2, $Out2>(Then<$Out2, $R2> t);
}

class _GpuReturnedCopyWithImpl<$R, $Out>
    extends ClassCopyWithBase<$R, GpuReturned, $Out>
    implements GpuReturnedCopyWith<$R, GpuReturned, $Out> {
  _GpuReturnedCopyWithImpl(super.value, super.then, super.then2);

  @override
  late final ClassMapperBase<GpuReturned> $mapper =
      GpuReturnedMapper.ensureInitialized();
  @override
  $R call({int? id}) => $apply(FieldCopyWithData({if (id != null) #id: id}));
  @override
  GpuReturned $make(CopyWithData data) =>
      GpuReturned(id: data.get(#id, or: $value.id));

  @override
  GpuReturnedCopyWith<$R2, GpuReturned, $Out2> $chain<$R2, $Out2>(
    Then<$Out2, $R2> t,
  ) => _GpuReturnedCopyWithImpl<$R2, $Out2>($value, $cast, t);
}

class GpuRefusedMapper extends SubClassMapperBase<GpuRefused> {
  GpuRefusedMapper._();

  static GpuRefusedMapper? _instance;
  static GpuRefusedMapper ensureInitialized() {
    if (_instance == null) {
      MapperContainer.globals.use(_instance = GpuRefusedMapper._());
      GpuReplyMapper.ensureInitialized().addSubMapper(_instance!);
    }
    return _instance!;
  }

  @override
  final String id = 'GpuRefused';

  static int _$id(GpuRefused v) => v.id;
  static const Field<GpuRefused, int> _f$id = Field('id', _$id);
  static String _$message(GpuRefused v) => v.message;
  static const Field<GpuRefused, String> _f$message = Field(
    'message',
    _$message,
  );

  @override
  final MappableFields<GpuRefused> fields = const {
    #id: _f$id,
    #message: _f$message,
  };

  @override
  final String discriminatorKey = 'result';
  @override
  final dynamic discriminatorValue = 'refused';
  @override
  late final ClassMapperBase superMapper = GpuReplyMapper.ensureInitialized();

  static GpuRefused _instantiate(DecodingData data) {
    return GpuRefused(id: data.dec(_f$id), message: data.dec(_f$message));
  }

  @override
  final Function instantiate = _instantiate;

  static GpuRefused fromMap(Map<String, dynamic> map) {
    return ensureInitialized().decodeMap<GpuRefused>(map);
  }

  static GpuRefused fromJson(String json) {
    return ensureInitialized().decodeJson<GpuRefused>(json);
  }
}

mixin GpuRefusedMappable {
  String toJson() {
    return GpuRefusedMapper.ensureInitialized().encodeJson<GpuRefused>(
      this as GpuRefused,
    );
  }

  Map<String, dynamic> toMap() {
    return GpuRefusedMapper.ensureInitialized().encodeMap<GpuRefused>(
      this as GpuRefused,
    );
  }

  GpuRefusedCopyWith<GpuRefused, GpuRefused, GpuRefused> get copyWith =>
      _GpuRefusedCopyWithImpl<GpuRefused, GpuRefused>(
        this as GpuRefused,
        $identity,
        $identity,
      );
  @override
  String toString() {
    return GpuRefusedMapper.ensureInitialized().stringifyValue(
      this as GpuRefused,
    );
  }

  @override
  bool operator ==(Object other) {
    return GpuRefusedMapper.ensureInitialized().equalsValue(
      this as GpuRefused,
      other,
    );
  }

  @override
  int get hashCode {
    return GpuRefusedMapper.ensureInitialized().hashValue(this as GpuRefused);
  }
}

extension GpuRefusedValueCopy<$R, $Out>
    on ObjectCopyWith<$R, GpuRefused, $Out> {
  GpuRefusedCopyWith<$R, GpuRefused, $Out> get $asGpuRefused =>
      $base.as((v, t, t2) => _GpuRefusedCopyWithImpl<$R, $Out>(v, t, t2));
}

abstract class GpuRefusedCopyWith<$R, $In extends GpuRefused, $Out>
    implements GpuReplyCopyWith<$R, $In, $Out> {
  @override
  $R call({int? id, String? message});
  GpuRefusedCopyWith<$R2, $In, $Out2> $chain<$R2, $Out2>(Then<$Out2, $R2> t);
}

class _GpuRefusedCopyWithImpl<$R, $Out>
    extends ClassCopyWithBase<$R, GpuRefused, $Out>
    implements GpuRefusedCopyWith<$R, GpuRefused, $Out> {
  _GpuRefusedCopyWithImpl(super.value, super.then, super.then2);

  @override
  late final ClassMapperBase<GpuRefused> $mapper =
      GpuRefusedMapper.ensureInitialized();
  @override
  $R call({int? id, String? message}) => $apply(
    FieldCopyWithData({
      if (id != null) #id: id,
      if (message != null) #message: message,
    }),
  );
  @override
  GpuRefused $make(CopyWithData data) => GpuRefused(
    id: data.get(#id, or: $value.id),
    message: data.get(#message, or: $value.message),
  );

  @override
  GpuRefusedCopyWith<$R2, GpuRefused, $Out2> $chain<$R2, $Out2>(
    Then<$Out2, $R2> t,
  ) => _GpuRefusedCopyWithImpl<$R2, $Out2>($value, $cast, t);
}

class GpuRecoveryRequiredMapper
    extends SubClassMapperBase<GpuRecoveryRequired> {
  GpuRecoveryRequiredMapper._();

  static GpuRecoveryRequiredMapper? _instance;
  static GpuRecoveryRequiredMapper ensureInitialized() {
    if (_instance == null) {
      MapperContainer.globals.use(_instance = GpuRecoveryRequiredMapper._());
      GpuReplyMapper.ensureInitialized().addSubMapper(_instance!);
    }
    return _instance!;
  }

  @override
  final String id = 'GpuRecoveryRequired';

  static int _$id(GpuRecoveryRequired v) => v.id;
  static const Field<GpuRecoveryRequired, int> _f$id = Field('id', _$id);
  static String _$message(GpuRecoveryRequired v) => v.message;
  static const Field<GpuRecoveryRequired, String> _f$message = Field(
    'message',
    _$message,
  );

  @override
  final MappableFields<GpuRecoveryRequired> fields = const {
    #id: _f$id,
    #message: _f$message,
  };

  @override
  final String discriminatorKey = 'result';
  @override
  final dynamic discriminatorValue = 'recovery_required';
  @override
  late final ClassMapperBase superMapper = GpuReplyMapper.ensureInitialized();

  static GpuRecoveryRequired _instantiate(DecodingData data) {
    return GpuRecoveryRequired(
      id: data.dec(_f$id),
      message: data.dec(_f$message),
    );
  }

  @override
  final Function instantiate = _instantiate;

  static GpuRecoveryRequired fromMap(Map<String, dynamic> map) {
    return ensureInitialized().decodeMap<GpuRecoveryRequired>(map);
  }

  static GpuRecoveryRequired fromJson(String json) {
    return ensureInitialized().decodeJson<GpuRecoveryRequired>(json);
  }
}

mixin GpuRecoveryRequiredMappable {
  String toJson() {
    return GpuRecoveryRequiredMapper.ensureInitialized()
        .encodeJson<GpuRecoveryRequired>(this as GpuRecoveryRequired);
  }

  Map<String, dynamic> toMap() {
    return GpuRecoveryRequiredMapper.ensureInitialized()
        .encodeMap<GpuRecoveryRequired>(this as GpuRecoveryRequired);
  }

  GpuRecoveryRequiredCopyWith<
    GpuRecoveryRequired,
    GpuRecoveryRequired,
    GpuRecoveryRequired
  >
  get copyWith =>
      _GpuRecoveryRequiredCopyWithImpl<
        GpuRecoveryRequired,
        GpuRecoveryRequired
      >(this as GpuRecoveryRequired, $identity, $identity);
  @override
  String toString() {
    return GpuRecoveryRequiredMapper.ensureInitialized().stringifyValue(
      this as GpuRecoveryRequired,
    );
  }

  @override
  bool operator ==(Object other) {
    return GpuRecoveryRequiredMapper.ensureInitialized().equalsValue(
      this as GpuRecoveryRequired,
      other,
    );
  }

  @override
  int get hashCode {
    return GpuRecoveryRequiredMapper.ensureInitialized().hashValue(
      this as GpuRecoveryRequired,
    );
  }
}

extension GpuRecoveryRequiredValueCopy<$R, $Out>
    on ObjectCopyWith<$R, GpuRecoveryRequired, $Out> {
  GpuRecoveryRequiredCopyWith<$R, GpuRecoveryRequired, $Out>
  get $asGpuRecoveryRequired => $base.as(
    (v, t, t2) => _GpuRecoveryRequiredCopyWithImpl<$R, $Out>(v, t, t2),
  );
}

abstract class GpuRecoveryRequiredCopyWith<
  $R,
  $In extends GpuRecoveryRequired,
  $Out
>
    implements GpuReplyCopyWith<$R, $In, $Out> {
  @override
  $R call({int? id, String? message});
  GpuRecoveryRequiredCopyWith<$R2, $In, $Out2> $chain<$R2, $Out2>(
    Then<$Out2, $R2> t,
  );
}

class _GpuRecoveryRequiredCopyWithImpl<$R, $Out>
    extends ClassCopyWithBase<$R, GpuRecoveryRequired, $Out>
    implements GpuRecoveryRequiredCopyWith<$R, GpuRecoveryRequired, $Out> {
  _GpuRecoveryRequiredCopyWithImpl(super.value, super.then, super.then2);

  @override
  late final ClassMapperBase<GpuRecoveryRequired> $mapper =
      GpuRecoveryRequiredMapper.ensureInitialized();
  @override
  $R call({int? id, String? message}) => $apply(
    FieldCopyWithData({
      if (id != null) #id: id,
      if (message != null) #message: message,
    }),
  );
  @override
  GpuRecoveryRequired $make(CopyWithData data) => GpuRecoveryRequired(
    id: data.get(#id, or: $value.id),
    message: data.get(#message, or: $value.message),
  );

  @override
  GpuRecoveryRequiredCopyWith<$R2, GpuRecoveryRequired, $Out2>
  $chain<$R2, $Out2>(Then<$Out2, $R2> t) =>
      _GpuRecoveryRequiredCopyWithImpl<$R2, $Out2>($value, $cast, t);
}

class GpuCallRecordedMapper extends SubClassMapperBase<GpuCallRecorded> {
  GpuCallRecordedMapper._();

  static GpuCallRecordedMapper? _instance;
  static GpuCallRecordedMapper ensureInitialized() {
    if (_instance == null) {
      MapperContainer.globals.use(_instance = GpuCallRecordedMapper._());
      GpuReplyMapper.ensureInitialized().addSubMapper(_instance!);
      ToolCallIdentityMapper.ensureInitialized();
    }
    return _instance!;
  }

  @override
  final String id = 'GpuCallRecorded';

  static int _$id(GpuCallRecorded v) => v.id;
  static const Field<GpuCallRecorded, int> _f$id = Field('id', _$id);
  static ToolCallIdentity _$identity(GpuCallRecorded v) => v.identity;
  static const Field<GpuCallRecorded, ToolCallIdentity> _f$identity = Field(
    'identity',
    _$identity,
  );
  static bool _$released(GpuCallRecorded v) => v.released;
  static const Field<GpuCallRecorded, bool> _f$released = Field(
    'released',
    _$released,
  );

  @override
  final MappableFields<GpuCallRecorded> fields = const {
    #id: _f$id,
    #identity: _f$identity,
    #released: _f$released,
  };

  @override
  final String discriminatorKey = 'result';
  @override
  final dynamic discriminatorValue = 'recorded';
  @override
  late final ClassMapperBase superMapper = GpuReplyMapper.ensureInitialized();

  static GpuCallRecorded _instantiate(DecodingData data) {
    return GpuCallRecorded(
      id: data.dec(_f$id),
      identity: data.dec(_f$identity),
      released: data.dec(_f$released),
    );
  }

  @override
  final Function instantiate = _instantiate;

  static GpuCallRecorded fromMap(Map<String, dynamic> map) {
    return ensureInitialized().decodeMap<GpuCallRecorded>(map);
  }

  static GpuCallRecorded fromJson(String json) {
    return ensureInitialized().decodeJson<GpuCallRecorded>(json);
  }
}

mixin GpuCallRecordedMappable {
  String toJson() {
    return GpuCallRecordedMapper.ensureInitialized()
        .encodeJson<GpuCallRecorded>(this as GpuCallRecorded);
  }

  Map<String, dynamic> toMap() {
    return GpuCallRecordedMapper.ensureInitialized().encodeMap<GpuCallRecorded>(
      this as GpuCallRecorded,
    );
  }

  GpuCallRecordedCopyWith<GpuCallRecorded, GpuCallRecorded, GpuCallRecorded>
  get copyWith =>
      _GpuCallRecordedCopyWithImpl<GpuCallRecorded, GpuCallRecorded>(
        this as GpuCallRecorded,
        $identity,
        $identity,
      );
  @override
  String toString() {
    return GpuCallRecordedMapper.ensureInitialized().stringifyValue(
      this as GpuCallRecorded,
    );
  }

  @override
  bool operator ==(Object other) {
    return GpuCallRecordedMapper.ensureInitialized().equalsValue(
      this as GpuCallRecorded,
      other,
    );
  }

  @override
  int get hashCode {
    return GpuCallRecordedMapper.ensureInitialized().hashValue(
      this as GpuCallRecorded,
    );
  }
}

extension GpuCallRecordedValueCopy<$R, $Out>
    on ObjectCopyWith<$R, GpuCallRecorded, $Out> {
  GpuCallRecordedCopyWith<$R, GpuCallRecorded, $Out> get $asGpuCallRecorded =>
      $base.as((v, t, t2) => _GpuCallRecordedCopyWithImpl<$R, $Out>(v, t, t2));
}

abstract class GpuCallRecordedCopyWith<$R, $In extends GpuCallRecorded, $Out>
    implements GpuReplyCopyWith<$R, $In, $Out> {
  ToolCallIdentityCopyWith<$R, ToolCallIdentity, ToolCallIdentity> get identity;
  @override
  $R call({int? id, ToolCallIdentity? identity, bool? released});
  GpuCallRecordedCopyWith<$R2, $In, $Out2> $chain<$R2, $Out2>(
    Then<$Out2, $R2> t,
  );
}

class _GpuCallRecordedCopyWithImpl<$R, $Out>
    extends ClassCopyWithBase<$R, GpuCallRecorded, $Out>
    implements GpuCallRecordedCopyWith<$R, GpuCallRecorded, $Out> {
  _GpuCallRecordedCopyWithImpl(super.value, super.then, super.then2);

  @override
  late final ClassMapperBase<GpuCallRecorded> $mapper =
      GpuCallRecordedMapper.ensureInitialized();
  @override
  ToolCallIdentityCopyWith<$R, ToolCallIdentity, ToolCallIdentity>
  get identity => $value.identity.copyWith.$chain((v) => call(identity: v));
  @override
  $R call({int? id, ToolCallIdentity? identity, bool? released}) => $apply(
    FieldCopyWithData({
      if (id != null) #id: id,
      if (identity != null) #identity: identity,
      if (released != null) #released: released,
    }),
  );
  @override
  GpuCallRecorded $make(CopyWithData data) => GpuCallRecorded(
    id: data.get(#id, or: $value.id),
    identity: data.get(#identity, or: $value.identity),
    released: data.get(#released, or: $value.released),
  );

  @override
  GpuCallRecordedCopyWith<$R2, GpuCallRecorded, $Out2> $chain<$R2, $Out2>(
    Then<$Out2, $R2> t,
  ) => _GpuCallRecordedCopyWithImpl<$R2, $Out2>($value, $cast, t);
}

