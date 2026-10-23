// coverage:ignore-file
// GENERATED CODE - DO NOT MODIFY BY HAND
// dart format off
// ignore_for_file: type=lint
// ignore_for_file: invalid_use_of_protected_member
// ignore_for_file: unused_element, unnecessary_cast, override_on_non_overriding_member
// ignore_for_file: strict_raw_type, inference_failure_on_untyped_parameter

part of 'role_colors.dart';

class RoleColorsMapper extends ClassMapperBase<RoleColors> {
  RoleColorsMapper._();

  static RoleColorsMapper? _instance;
  static RoleColorsMapper ensureInitialized() {
    if (_instance == null) {
      MapperContainer.globals.use(_instance = RoleColorsMapper._());
    }
    return _instance!;
  }

  @override
  final String id = 'RoleColors';

  static Color _$text(RoleColors v) => v.text;
  static const Field<RoleColors, Color> _f$text = Field('text', _$text);
  static Color _$subtle(RoleColors v) => v.subtle;
  static const Field<RoleColors, Color> _f$subtle = Field('subtle', _$subtle);
  static Color _$subtleStrong(RoleColors v) => v.subtleStrong;
  static const Field<RoleColors, Color> _f$subtleStrong = Field(
    'subtleStrong',
    _$subtleStrong,
  );
  static Color _$border(RoleColors v) => v.border;
  static const Field<RoleColors, Color> _f$border = Field('border', _$border);
  static Color _$solid(RoleColors v) => v.solid;
  static const Field<RoleColors, Color> _f$solid = Field('solid', _$solid);
  static Color _$onSolid(RoleColors v) => v.onSolid;
  static const Field<RoleColors, Color> _f$onSolid = Field(
    'onSolid',
    _$onSolid,
  );

  @override
  final MappableFields<RoleColors> fields = const {
    #text: _f$text,
    #subtle: _f$subtle,
    #subtleStrong: _f$subtleStrong,
    #border: _f$border,
    #solid: _f$solid,
    #onSolid: _f$onSolid,
  };

  static RoleColors _instantiate(DecodingData data) {
    return RoleColors(
      text: data.dec(_f$text),
      subtle: data.dec(_f$subtle),
      subtleStrong: data.dec(_f$subtleStrong),
      border: data.dec(_f$border),
      solid: data.dec(_f$solid),
      onSolid: data.dec(_f$onSolid),
    );
  }

  @override
  final Function instantiate = _instantiate;

  static RoleColors fromMap(Map<String, dynamic> map) {
    return ensureInitialized().decodeMap<RoleColors>(map);
  }

  static RoleColors fromJson(String json) {
    return ensureInitialized().decodeJson<RoleColors>(json);
  }
}

mixin RoleColorsMappable {
  String toJson() {
    return RoleColorsMapper.ensureInitialized().encodeJson<RoleColors>(
      this as RoleColors,
    );
  }

  Map<String, dynamic> toMap() {
    return RoleColorsMapper.ensureInitialized().encodeMap<RoleColors>(
      this as RoleColors,
    );
  }

  RoleColorsCopyWith<RoleColors, RoleColors, RoleColors> get copyWith =>
      _RoleColorsCopyWithImpl<RoleColors, RoleColors>(
        this as RoleColors,
        $identity,
        $identity,
      );
  @override
  String toString() {
    return RoleColorsMapper.ensureInitialized().stringifyValue(
      this as RoleColors,
    );
  }

  @override
  bool operator ==(Object other) {
    return RoleColorsMapper.ensureInitialized().equalsValue(
      this as RoleColors,
      other,
    );
  }

  @override
  int get hashCode {
    return RoleColorsMapper.ensureInitialized().hashValue(this as RoleColors);
  }
}

extension RoleColorsValueCopy<$R, $Out>
    on ObjectCopyWith<$R, RoleColors, $Out> {
  RoleColorsCopyWith<$R, RoleColors, $Out> get $asRoleColors =>
      $base.as((v, t, t2) => _RoleColorsCopyWithImpl<$R, $Out>(v, t, t2));
}

abstract class RoleColorsCopyWith<$R, $In extends RoleColors, $Out>
    implements ClassCopyWith<$R, $In, $Out> {
  $R call({
    Color? text,
    Color? subtle,
    Color? subtleStrong,
    Color? border,
    Color? solid,
    Color? onSolid,
  });
  RoleColorsCopyWith<$R2, $In, $Out2> $chain<$R2, $Out2>(Then<$Out2, $R2> t);
}

class _RoleColorsCopyWithImpl<$R, $Out>
    extends ClassCopyWithBase<$R, RoleColors, $Out>
    implements RoleColorsCopyWith<$R, RoleColors, $Out> {
  _RoleColorsCopyWithImpl(super.value, super.then, super.then2);

  @override
  late final ClassMapperBase<RoleColors> $mapper =
      RoleColorsMapper.ensureInitialized();
  @override
  $R call({
    Color? text,
    Color? subtle,
    Color? subtleStrong,
    Color? border,
    Color? solid,
    Color? onSolid,
  }) => $apply(
    FieldCopyWithData({
      if (text != null) #text: text,
      if (subtle != null) #subtle: subtle,
      if (subtleStrong != null) #subtleStrong: subtleStrong,
      if (border != null) #border: border,
      if (solid != null) #solid: solid,
      if (onSolid != null) #onSolid: onSolid,
    }),
  );
  @override
  RoleColors $make(CopyWithData data) => RoleColors(
    text: data.get(#text, or: $value.text),
    subtle: data.get(#subtle, or: $value.subtle),
    subtleStrong: data.get(#subtleStrong, or: $value.subtleStrong),
    border: data.get(#border, or: $value.border),
    solid: data.get(#solid, or: $value.solid),
    onSolid: data.get(#onSolid, or: $value.onSolid),
  );

  @override
  RoleColorsCopyWith<$R2, RoleColors, $Out2> $chain<$R2, $Out2>(
    Then<$Out2, $R2> t,
  ) => _RoleColorsCopyWithImpl<$R2, $Out2>($value, $cast, t);
}

