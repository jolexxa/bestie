// coverage:ignore-file
// GENERATED CODE - DO NOT MODIFY BY HAND
// dart format off
// ignore_for_file: type=lint
// ignore_for_file: invalid_use_of_protected_member
// ignore_for_file: unused_element, unnecessary_cast, override_on_non_overriding_member
// ignore_for_file: strict_raw_type, inference_failure_on_untyped_parameter

part of 'size_class.dart';

class SizeClassMapper extends ClassMapperBase<SizeClass> {
  SizeClassMapper._();

  static SizeClassMapper? _instance;
  static SizeClassMapper ensureInitialized() {
    if (_instance == null) {
      MapperContainer.globals.use(_instance = SizeClassMapper._());
    }
    return _instance!;
  }

  @override
  final String id = 'SizeClass';

  static WidthClass _$width(SizeClass v) => v.width;
  static const Field<SizeClass, WidthClass> _f$width = Field('width', _$width);
  static HeightClass _$height(SizeClass v) => v.height;
  static const Field<SizeClass, HeightClass> _f$height = Field(
    'height',
    _$height,
  );

  @override
  final MappableFields<SizeClass> fields = const {
    #width: _f$width,
    #height: _f$height,
  };

  static SizeClass _instantiate(DecodingData data) {
    return SizeClass(width: data.dec(_f$width), height: data.dec(_f$height));
  }

  @override
  final Function instantiate = _instantiate;

  static SizeClass fromMap(Map<String, dynamic> map) {
    return ensureInitialized().decodeMap<SizeClass>(map);
  }

  static SizeClass fromJson(String json) {
    return ensureInitialized().decodeJson<SizeClass>(json);
  }
}

mixin SizeClassMappable {
  String toJson() {
    return SizeClassMapper.ensureInitialized().encodeJson<SizeClass>(
      this as SizeClass,
    );
  }

  Map<String, dynamic> toMap() {
    return SizeClassMapper.ensureInitialized().encodeMap<SizeClass>(
      this as SizeClass,
    );
  }

  SizeClassCopyWith<SizeClass, SizeClass, SizeClass> get copyWith =>
      _SizeClassCopyWithImpl<SizeClass, SizeClass>(
        this as SizeClass,
        $identity,
        $identity,
      );
  @override
  String toString() {
    return SizeClassMapper.ensureInitialized().stringifyValue(
      this as SizeClass,
    );
  }

  @override
  bool operator ==(Object other) {
    return SizeClassMapper.ensureInitialized().equalsValue(
      this as SizeClass,
      other,
    );
  }

  @override
  int get hashCode {
    return SizeClassMapper.ensureInitialized().hashValue(this as SizeClass);
  }
}

extension SizeClassValueCopy<$R, $Out> on ObjectCopyWith<$R, SizeClass, $Out> {
  SizeClassCopyWith<$R, SizeClass, $Out> get $asSizeClass =>
      $base.as((v, t, t2) => _SizeClassCopyWithImpl<$R, $Out>(v, t, t2));
}

abstract class SizeClassCopyWith<$R, $In extends SizeClass, $Out>
    implements ClassCopyWith<$R, $In, $Out> {
  $R call({WidthClass? width, HeightClass? height});
  SizeClassCopyWith<$R2, $In, $Out2> $chain<$R2, $Out2>(Then<$Out2, $R2> t);
}

class _SizeClassCopyWithImpl<$R, $Out>
    extends ClassCopyWithBase<$R, SizeClass, $Out>
    implements SizeClassCopyWith<$R, SizeClass, $Out> {
  _SizeClassCopyWithImpl(super.value, super.then, super.then2);

  @override
  late final ClassMapperBase<SizeClass> $mapper =
      SizeClassMapper.ensureInitialized();
  @override
  $R call({WidthClass? width, HeightClass? height}) => $apply(
    FieldCopyWithData({
      if (width != null) #width: width,
      if (height != null) #height: height,
    }),
  );
  @override
  SizeClass $make(CopyWithData data) => SizeClass(
    width: data.get(#width, or: $value.width),
    height: data.get(#height, or: $value.height),
  );

  @override
  SizeClassCopyWith<$R2, SizeClass, $Out2> $chain<$R2, $Out2>(
    Then<$Out2, $R2> t,
  ) => _SizeClassCopyWithImpl<$R2, $Out2>($value, $cast, t);
}

