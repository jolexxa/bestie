// coverage:ignore-file
// GENERATED CODE - DO NOT MODIFY BY HAND
// dart format off
// ignore_for_file: type=lint
// ignore_for_file: invalid_use_of_protected_member
// ignore_for_file: unused_element, unnecessary_cast, override_on_non_overriding_member
// ignore_for_file: strict_raw_type, inference_failure_on_untyped_parameter

part of 'sandbox_readiness.dart';

class SandboxInitializationFailedMapper
    extends ClassMapperBase<SandboxInitializationFailed> {
  SandboxInitializationFailedMapper._();

  static SandboxInitializationFailedMapper? _instance;
  static SandboxInitializationFailedMapper ensureInitialized() {
    if (_instance == null) {
      MapperContainer.globals.use(
        _instance = SandboxInitializationFailedMapper._(),
      );
    }
    return _instance!;
  }

  @override
  final String id = 'SandboxInitializationFailed';

  static String _$reason(SandboxInitializationFailed v) => v.reason;
  static const Field<SandboxInitializationFailed, String> _f$reason = Field(
    'reason',
    _$reason,
  );
  static bool _$canRequestParentAccess(SandboxInitializationFailed v) =>
      v.canRequestParentAccess;
  static const Field<SandboxInitializationFailed, bool>
  _f$canRequestParentAccess = Field(
    'canRequestParentAccess',
    _$canRequestParentAccess,
    opt: true,
    def: false,
  );

  @override
  final MappableFields<SandboxInitializationFailed> fields = const {
    #reason: _f$reason,
    #canRequestParentAccess: _f$canRequestParentAccess,
  };

  static SandboxInitializationFailed _instantiate(DecodingData data) {
    return SandboxInitializationFailed(
      data.dec(_f$reason),
      canRequestParentAccess: data.dec(_f$canRequestParentAccess),
    );
  }

  @override
  final Function instantiate = _instantiate;

  static SandboxInitializationFailed fromMap(Map<String, dynamic> map) {
    return ensureInitialized().decodeMap<SandboxInitializationFailed>(map);
  }

  static SandboxInitializationFailed fromJson(String json) {
    return ensureInitialized().decodeJson<SandboxInitializationFailed>(json);
  }
}

mixin SandboxInitializationFailedMappable {
  String toJson() {
    return SandboxInitializationFailedMapper.ensureInitialized()
        .encodeJson<SandboxInitializationFailed>(
          this as SandboxInitializationFailed,
        );
  }

  Map<String, dynamic> toMap() {
    return SandboxInitializationFailedMapper.ensureInitialized()
        .encodeMap<SandboxInitializationFailed>(
          this as SandboxInitializationFailed,
        );
  }

  SandboxInitializationFailedCopyWith<
    SandboxInitializationFailed,
    SandboxInitializationFailed,
    SandboxInitializationFailed
  >
  get copyWith =>
      _SandboxInitializationFailedCopyWithImpl<
        SandboxInitializationFailed,
        SandboxInitializationFailed
      >(this as SandboxInitializationFailed, $identity, $identity);
  @override
  String toString() {
    return SandboxInitializationFailedMapper.ensureInitialized().stringifyValue(
      this as SandboxInitializationFailed,
    );
  }

  @override
  bool operator ==(Object other) {
    return SandboxInitializationFailedMapper.ensureInitialized().equalsValue(
      this as SandboxInitializationFailed,
      other,
    );
  }

  @override
  int get hashCode {
    return SandboxInitializationFailedMapper.ensureInitialized().hashValue(
      this as SandboxInitializationFailed,
    );
  }
}

extension SandboxInitializationFailedValueCopy<$R, $Out>
    on ObjectCopyWith<$R, SandboxInitializationFailed, $Out> {
  SandboxInitializationFailedCopyWith<$R, SandboxInitializationFailed, $Out>
  get $asSandboxInitializationFailed => $base.as(
    (v, t, t2) => _SandboxInitializationFailedCopyWithImpl<$R, $Out>(v, t, t2),
  );
}

abstract class SandboxInitializationFailedCopyWith<
  $R,
  $In extends SandboxInitializationFailed,
  $Out
>
    implements ClassCopyWith<$R, $In, $Out> {
  $R call({String? reason, bool? canRequestParentAccess});
  SandboxInitializationFailedCopyWith<$R2, $In, $Out2> $chain<$R2, $Out2>(
    Then<$Out2, $R2> t,
  );
}

class _SandboxInitializationFailedCopyWithImpl<$R, $Out>
    extends ClassCopyWithBase<$R, SandboxInitializationFailed, $Out>
    implements
        SandboxInitializationFailedCopyWith<
          $R,
          SandboxInitializationFailed,
          $Out
        > {
  _SandboxInitializationFailedCopyWithImpl(
    super.value,
    super.then,
    super.then2,
  );

  @override
  late final ClassMapperBase<SandboxInitializationFailed> $mapper =
      SandboxInitializationFailedMapper.ensureInitialized();
  @override
  $R call({String? reason, bool? canRequestParentAccess}) => $apply(
    FieldCopyWithData({
      if (reason != null) #reason: reason,
      if (canRequestParentAccess != null)
        #canRequestParentAccess: canRequestParentAccess,
    }),
  );
  @override
  SandboxInitializationFailed $make(CopyWithData data) =>
      SandboxInitializationFailed(
        data.get(#reason, or: $value.reason),
        canRequestParentAccess: data.get(
          #canRequestParentAccess,
          or: $value.canRequestParentAccess,
        ),
      );

  @override
  SandboxInitializationFailedCopyWith<$R2, SandboxInitializationFailed, $Out2>
  $chain<$R2, $Out2>(Then<$Out2, $R2> t) =>
      _SandboxInitializationFailedCopyWithImpl<$R2, $Out2>($value, $cast, t);
}

