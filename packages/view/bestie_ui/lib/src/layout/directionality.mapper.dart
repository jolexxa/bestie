// coverage:ignore-file
// GENERATED CODE - DO NOT MODIFY BY HAND
// dart format off
// ignore_for_file: type=lint
// ignore_for_file: invalid_use_of_protected_member
// ignore_for_file: unused_element, unnecessary_cast, override_on_non_overriding_member
// ignore_for_file: strict_raw_type, inference_failure_on_untyped_parameter

part of 'directionality.dart';

class DirectionalInsetsMapper extends ClassMapperBase<DirectionalInsets> {
  DirectionalInsetsMapper._();

  static DirectionalInsetsMapper? _instance;
  static DirectionalInsetsMapper ensureInitialized() {
    if (_instance == null) {
      MapperContainer.globals.use(_instance = DirectionalInsetsMapper._());
    }
    return _instance!;
  }

  @override
  final String id = 'DirectionalInsets';

  static double _$start(DirectionalInsets v) => v.start;
  static const Field<DirectionalInsets, double> _f$start = Field(
    'start',
    _$start,
    opt: true,
    def: 0,
  );
  static double _$top(DirectionalInsets v) => v.top;
  static const Field<DirectionalInsets, double> _f$top = Field(
    'top',
    _$top,
    opt: true,
    def: 0,
  );
  static double _$end(DirectionalInsets v) => v.end;
  static const Field<DirectionalInsets, double> _f$end = Field(
    'end',
    _$end,
    opt: true,
    def: 0,
  );
  static double _$bottom(DirectionalInsets v) => v.bottom;
  static const Field<DirectionalInsets, double> _f$bottom = Field(
    'bottom',
    _$bottom,
    opt: true,
    def: 0,
  );

  @override
  final MappableFields<DirectionalInsets> fields = const {
    #start: _f$start,
    #top: _f$top,
    #end: _f$end,
    #bottom: _f$bottom,
  };

  static DirectionalInsets _instantiate(DecodingData data) {
    return DirectionalInsets(
      start: data.dec(_f$start),
      top: data.dec(_f$top),
      end: data.dec(_f$end),
      bottom: data.dec(_f$bottom),
    );
  }

  @override
  final Function instantiate = _instantiate;

  static DirectionalInsets fromMap(Map<String, dynamic> map) {
    return ensureInitialized().decodeMap<DirectionalInsets>(map);
  }

  static DirectionalInsets fromJson(String json) {
    return ensureInitialized().decodeJson<DirectionalInsets>(json);
  }
}

mixin DirectionalInsetsMappable {
  String toJson() {
    return DirectionalInsetsMapper.ensureInitialized()
        .encodeJson<DirectionalInsets>(this as DirectionalInsets);
  }

  Map<String, dynamic> toMap() {
    return DirectionalInsetsMapper.ensureInitialized()
        .encodeMap<DirectionalInsets>(this as DirectionalInsets);
  }

  DirectionalInsetsCopyWith<
    DirectionalInsets,
    DirectionalInsets,
    DirectionalInsets
  >
  get copyWith =>
      _DirectionalInsetsCopyWithImpl<DirectionalInsets, DirectionalInsets>(
        this as DirectionalInsets,
        $identity,
        $identity,
      );
  @override
  String toString() {
    return DirectionalInsetsMapper.ensureInitialized().stringifyValue(
      this as DirectionalInsets,
    );
  }

  @override
  bool operator ==(Object other) {
    return DirectionalInsetsMapper.ensureInitialized().equalsValue(
      this as DirectionalInsets,
      other,
    );
  }

  @override
  int get hashCode {
    return DirectionalInsetsMapper.ensureInitialized().hashValue(
      this as DirectionalInsets,
    );
  }
}

extension DirectionalInsetsValueCopy<$R, $Out>
    on ObjectCopyWith<$R, DirectionalInsets, $Out> {
  DirectionalInsetsCopyWith<$R, DirectionalInsets, $Out>
  get $asDirectionalInsets => $base.as(
    (v, t, t2) => _DirectionalInsetsCopyWithImpl<$R, $Out>(v, t, t2),
  );
}

abstract class DirectionalInsetsCopyWith<
  $R,
  $In extends DirectionalInsets,
  $Out
>
    implements ClassCopyWith<$R, $In, $Out> {
  $R call({double? start, double? top, double? end, double? bottom});
  DirectionalInsetsCopyWith<$R2, $In, $Out2> $chain<$R2, $Out2>(
    Then<$Out2, $R2> t,
  );
}

class _DirectionalInsetsCopyWithImpl<$R, $Out>
    extends ClassCopyWithBase<$R, DirectionalInsets, $Out>
    implements DirectionalInsetsCopyWith<$R, DirectionalInsets, $Out> {
  _DirectionalInsetsCopyWithImpl(super.value, super.then, super.then2);

  @override
  late final ClassMapperBase<DirectionalInsets> $mapper =
      DirectionalInsetsMapper.ensureInitialized();
  @override
  $R call({double? start, double? top, double? end, double? bottom}) => $apply(
    FieldCopyWithData({
      if (start != null) #start: start,
      if (top != null) #top: top,
      if (end != null) #end: end,
      if (bottom != null) #bottom: bottom,
    }),
  );
  @override
  DirectionalInsets $make(CopyWithData data) => DirectionalInsets(
    start: data.get(#start, or: $value.start),
    top: data.get(#top, or: $value.top),
    end: data.get(#end, or: $value.end),
    bottom: data.get(#bottom, or: $value.bottom),
  );

  @override
  DirectionalInsetsCopyWith<$R2, DirectionalInsets, $Out2> $chain<$R2, $Out2>(
    Then<$Out2, $R2> t,
  ) => _DirectionalInsetsCopyWithImpl<$R2, $Out2>($value, $cast, t);
}

