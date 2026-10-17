// coverage:ignore-file
// GENERATED CODE - DO NOT MODIFY BY HAND
// dart format off
// ignore_for_file: type=lint
// ignore_for_file: invalid_use_of_protected_member
// ignore_for_file: unused_element, unnecessary_cast, override_on_non_overriding_member
// ignore_for_file: strict_raw_type, inference_failure_on_untyped_parameter

part of 'glitter_field.dart';

class GlitterPaletteMapper extends ClassMapperBase<GlitterPalette> {
  GlitterPaletteMapper._();

  static GlitterPaletteMapper? _instance;
  static GlitterPaletteMapper ensureInitialized() {
    if (_instance == null) {
      MapperContainer.globals.use(_instance = GlitterPaletteMapper._());
    }
    return _instance!;
  }

  @override
  final String id = 'GlitterPalette';

  static Color _$fill(GlitterPalette v) => v.fill;
  static const Field<GlitterPalette, Color> _f$fill = Field('fill', _$fill);
  static Color _$resting(GlitterPalette v) => v.resting;
  static const Field<GlitterPalette, Color> _f$resting = Field(
    'resting',
    _$resting,
  );
  static Color _$rising(GlitterPalette v) => v.rising;
  static const Field<GlitterPalette, Color> _f$rising = Field(
    'rising',
    _$rising,
  );
  static Color _$peak(GlitterPalette v) => v.peak;
  static const Field<GlitterPalette, Color> _f$peak = Field('peak', _$peak);

  @override
  final MappableFields<GlitterPalette> fields = const {
    #fill: _f$fill,
    #resting: _f$resting,
    #rising: _f$rising,
    #peak: _f$peak,
  };

  static GlitterPalette _instantiate(DecodingData data) {
    return GlitterPalette(
      fill: data.dec(_f$fill),
      resting: data.dec(_f$resting),
      rising: data.dec(_f$rising),
      peak: data.dec(_f$peak),
    );
  }

  @override
  final Function instantiate = _instantiate;

  static GlitterPalette fromMap(Map<String, dynamic> map) {
    return ensureInitialized().decodeMap<GlitterPalette>(map);
  }

  static GlitterPalette fromJson(String json) {
    return ensureInitialized().decodeJson<GlitterPalette>(json);
  }
}

mixin GlitterPaletteMappable {
  String toJson() {
    return GlitterPaletteMapper.ensureInitialized().encodeJson<GlitterPalette>(
      this as GlitterPalette,
    );
  }

  Map<String, dynamic> toMap() {
    return GlitterPaletteMapper.ensureInitialized().encodeMap<GlitterPalette>(
      this as GlitterPalette,
    );
  }

  GlitterPaletteCopyWith<GlitterPalette, GlitterPalette, GlitterPalette>
  get copyWith => _GlitterPaletteCopyWithImpl<GlitterPalette, GlitterPalette>(
    this as GlitterPalette,
    $identity,
    $identity,
  );
  @override
  String toString() {
    return GlitterPaletteMapper.ensureInitialized().stringifyValue(
      this as GlitterPalette,
    );
  }

  @override
  bool operator ==(Object other) {
    return GlitterPaletteMapper.ensureInitialized().equalsValue(
      this as GlitterPalette,
      other,
    );
  }

  @override
  int get hashCode {
    return GlitterPaletteMapper.ensureInitialized().hashValue(
      this as GlitterPalette,
    );
  }
}

extension GlitterPaletteValueCopy<$R, $Out>
    on ObjectCopyWith<$R, GlitterPalette, $Out> {
  GlitterPaletteCopyWith<$R, GlitterPalette, $Out> get $asGlitterPalette =>
      $base.as((v, t, t2) => _GlitterPaletteCopyWithImpl<$R, $Out>(v, t, t2));
}

abstract class GlitterPaletteCopyWith<$R, $In extends GlitterPalette, $Out>
    implements ClassCopyWith<$R, $In, $Out> {
  $R call({Color? fill, Color? resting, Color? rising, Color? peak});
  GlitterPaletteCopyWith<$R2, $In, $Out2> $chain<$R2, $Out2>(
    Then<$Out2, $R2> t,
  );
}

class _GlitterPaletteCopyWithImpl<$R, $Out>
    extends ClassCopyWithBase<$R, GlitterPalette, $Out>
    implements GlitterPaletteCopyWith<$R, GlitterPalette, $Out> {
  _GlitterPaletteCopyWithImpl(super.value, super.then, super.then2);

  @override
  late final ClassMapperBase<GlitterPalette> $mapper =
      GlitterPaletteMapper.ensureInitialized();
  @override
  $R call({Color? fill, Color? resting, Color? rising, Color? peak}) => $apply(
    FieldCopyWithData({
      if (fill != null) #fill: fill,
      if (resting != null) #resting: resting,
      if (rising != null) #rising: rising,
      if (peak != null) #peak: peak,
    }),
  );
  @override
  GlitterPalette $make(CopyWithData data) => GlitterPalette(
    fill: data.get(#fill, or: $value.fill),
    resting: data.get(#resting, or: $value.resting),
    rising: data.get(#rising, or: $value.rising),
    peak: data.get(#peak, or: $value.peak),
  );

  @override
  GlitterPaletteCopyWith<$R2, GlitterPalette, $Out2> $chain<$R2, $Out2>(
    Then<$Out2, $R2> t,
  ) => _GlitterPaletteCopyWithImpl<$R2, $Out2>($value, $cast, t);
}

