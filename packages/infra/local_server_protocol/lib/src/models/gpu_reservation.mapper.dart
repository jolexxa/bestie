// coverage:ignore-file
// GENERATED CODE - DO NOT MODIFY BY HAND
// dart format off
// ignore_for_file: type=lint
// ignore_for_file: invalid_use_of_protected_member
// ignore_for_file: unused_element, unnecessary_cast, override_on_non_overriding_member
// ignore_for_file: strict_raw_type, inference_failure_on_untyped_parameter

part of 'gpu_reservation.dart';

class GpuCommandMapper extends ClassMapperBase<GpuCommand> {
  GpuCommandMapper._();

  static GpuCommandMapper? _instance;
  static GpuCommandMapper ensureInitialized() {
    if (_instance == null) {
      MapperContainer.globals.use(_instance = GpuCommandMapper._());
      ReserveGpuMapper.ensureInitialized();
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

