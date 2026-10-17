// coverage:ignore-file
// GENERATED CODE - DO NOT MODIFY BY HAND
// dart format off
// ignore_for_file: type=lint
// ignore_for_file: invalid_use_of_protected_member
// ignore_for_file: unused_element, unnecessary_cast, override_on_non_overriding_member
// ignore_for_file: strict_raw_type, inference_failure_on_untyped_parameter

part of 'top_bar.dart';

class TopBarGeometryMapper extends ClassMapperBase<TopBarGeometry> {
  TopBarGeometryMapper._();

  static TopBarGeometryMapper? _instance;
  static TopBarGeometryMapper ensureInitialized() {
    if (_instance == null) {
      MapperContainer.globals.use(_instance = TopBarGeometryMapper._());
    }
    return _instance!;
  }

  @override
  final String id = 'TopBarGeometry';

  static int _$contentLeft(TopBarGeometry v) => v.contentLeft;
  static const Field<TopBarGeometry, int> _f$contentLeft = Field(
    'contentLeft',
    _$contentLeft,
  );
  static int _$contentRight(TopBarGeometry v) => v.contentRight;
  static const Field<TopBarGeometry, int> _f$contentRight = Field(
    'contentRight',
    _$contentRight,
  );
  static int _$workspaceLeft(TopBarGeometry v) => v.workspaceLeft;
  static const Field<TopBarGeometry, int> _f$workspaceLeft = Field(
    'workspaceLeft',
    _$workspaceLeft,
  );

  @override
  final MappableFields<TopBarGeometry> fields = const {
    #contentLeft: _f$contentLeft,
    #contentRight: _f$contentRight,
    #workspaceLeft: _f$workspaceLeft,
  };

  static TopBarGeometry _instantiate(DecodingData data) {
    return TopBarGeometry(
      contentLeft: data.dec(_f$contentLeft),
      contentRight: data.dec(_f$contentRight),
      workspaceLeft: data.dec(_f$workspaceLeft),
    );
  }

  @override
  final Function instantiate = _instantiate;

  static TopBarGeometry fromMap(Map<String, dynamic> map) {
    return ensureInitialized().decodeMap<TopBarGeometry>(map);
  }

  static TopBarGeometry fromJson(String json) {
    return ensureInitialized().decodeJson<TopBarGeometry>(json);
  }
}

mixin TopBarGeometryMappable {
  String toJson() {
    return TopBarGeometryMapper.ensureInitialized().encodeJson<TopBarGeometry>(
      this as TopBarGeometry,
    );
  }

  Map<String, dynamic> toMap() {
    return TopBarGeometryMapper.ensureInitialized().encodeMap<TopBarGeometry>(
      this as TopBarGeometry,
    );
  }

  TopBarGeometryCopyWith<TopBarGeometry, TopBarGeometry, TopBarGeometry>
  get copyWith => _TopBarGeometryCopyWithImpl<TopBarGeometry, TopBarGeometry>(
    this as TopBarGeometry,
    $identity,
    $identity,
  );
  @override
  String toString() {
    return TopBarGeometryMapper.ensureInitialized().stringifyValue(
      this as TopBarGeometry,
    );
  }

  @override
  bool operator ==(Object other) {
    return TopBarGeometryMapper.ensureInitialized().equalsValue(
      this as TopBarGeometry,
      other,
    );
  }

  @override
  int get hashCode {
    return TopBarGeometryMapper.ensureInitialized().hashValue(
      this as TopBarGeometry,
    );
  }
}

extension TopBarGeometryValueCopy<$R, $Out>
    on ObjectCopyWith<$R, TopBarGeometry, $Out> {
  TopBarGeometryCopyWith<$R, TopBarGeometry, $Out> get $asTopBarGeometry =>
      $base.as((v, t, t2) => _TopBarGeometryCopyWithImpl<$R, $Out>(v, t, t2));
}

abstract class TopBarGeometryCopyWith<$R, $In extends TopBarGeometry, $Out>
    implements ClassCopyWith<$R, $In, $Out> {
  $R call({int? contentLeft, int? contentRight, int? workspaceLeft});
  TopBarGeometryCopyWith<$R2, $In, $Out2> $chain<$R2, $Out2>(
    Then<$Out2, $R2> t,
  );
}

class _TopBarGeometryCopyWithImpl<$R, $Out>
    extends ClassCopyWithBase<$R, TopBarGeometry, $Out>
    implements TopBarGeometryCopyWith<$R, TopBarGeometry, $Out> {
  _TopBarGeometryCopyWithImpl(super.value, super.then, super.then2);

  @override
  late final ClassMapperBase<TopBarGeometry> $mapper =
      TopBarGeometryMapper.ensureInitialized();
  @override
  $R call({int? contentLeft, int? contentRight, int? workspaceLeft}) => $apply(
    FieldCopyWithData({
      if (contentLeft != null) #contentLeft: contentLeft,
      if (contentRight != null) #contentRight: contentRight,
      if (workspaceLeft != null) #workspaceLeft: workspaceLeft,
    }),
  );
  @override
  TopBarGeometry $make(CopyWithData data) => TopBarGeometry(
    contentLeft: data.get(#contentLeft, or: $value.contentLeft),
    contentRight: data.get(#contentRight, or: $value.contentRight),
    workspaceLeft: data.get(#workspaceLeft, or: $value.workspaceLeft),
  );

  @override
  TopBarGeometryCopyWith<$R2, TopBarGeometry, $Out2> $chain<$R2, $Out2>(
    Then<$Out2, $R2> t,
  ) => _TopBarGeometryCopyWithImpl<$R2, $Out2>($value, $cast, t);
}

