// coverage:ignore-file
// GENERATED CODE - DO NOT MODIFY BY HAND
// dart format off
// ignore_for_file: type=lint
// ignore_for_file: invalid_use_of_protected_member
// ignore_for_file: unused_element, unnecessary_cast, override_on_non_overriding_member
// ignore_for_file: strict_raw_type, inference_failure_on_untyped_parameter

part of 'key_hint.dart';

class KeyHintMapper extends ClassMapperBase<KeyHint> {
  KeyHintMapper._();

  static KeyHintMapper? _instance;
  static KeyHintMapper ensureInitialized() {
    if (_instance == null) {
      MapperContainer.globals.use(_instance = KeyHintMapper._());
    }
    return _instance!;
  }

  @override
  final String id = 'KeyHint';

  static String _$key(KeyHint v) => v.key;
  static const Field<KeyHint, String> _f$key = Field('key', _$key);
  static String _$label(KeyHint v) => v.label;
  static const Field<KeyHint, String> _f$label = Field('label', _$label);
  static bool _$icon(KeyHint v) => v.icon;
  static const Field<KeyHint, bool> _f$icon = Field(
    'icon',
    _$icon,
    opt: true,
    def: false,
  );

  @override
  final MappableFields<KeyHint> fields = const {
    #key: _f$key,
    #label: _f$label,
    #icon: _f$icon,
  };

  static KeyHint _instantiate(DecodingData data) {
    return KeyHint(
      data.dec(_f$key),
      data.dec(_f$label),
      icon: data.dec(_f$icon),
    );
  }

  @override
  final Function instantiate = _instantiate;

  static KeyHint fromMap(Map<String, dynamic> map) {
    return ensureInitialized().decodeMap<KeyHint>(map);
  }

  static KeyHint fromJson(String json) {
    return ensureInitialized().decodeJson<KeyHint>(json);
  }
}

mixin KeyHintMappable {
  String toJson() {
    return KeyHintMapper.ensureInitialized().encodeJson<KeyHint>(
      this as KeyHint,
    );
  }

  Map<String, dynamic> toMap() {
    return KeyHintMapper.ensureInitialized().encodeMap<KeyHint>(
      this as KeyHint,
    );
  }

  KeyHintCopyWith<KeyHint, KeyHint, KeyHint> get copyWith =>
      _KeyHintCopyWithImpl<KeyHint, KeyHint>(
        this as KeyHint,
        $identity,
        $identity,
      );
  @override
  String toString() {
    return KeyHintMapper.ensureInitialized().stringifyValue(this as KeyHint);
  }

  @override
  bool operator ==(Object other) {
    return KeyHintMapper.ensureInitialized().equalsValue(
      this as KeyHint,
      other,
    );
  }

  @override
  int get hashCode {
    return KeyHintMapper.ensureInitialized().hashValue(this as KeyHint);
  }
}

extension KeyHintValueCopy<$R, $Out> on ObjectCopyWith<$R, KeyHint, $Out> {
  KeyHintCopyWith<$R, KeyHint, $Out> get $asKeyHint =>
      $base.as((v, t, t2) => _KeyHintCopyWithImpl<$R, $Out>(v, t, t2));
}

abstract class KeyHintCopyWith<$R, $In extends KeyHint, $Out>
    implements ClassCopyWith<$R, $In, $Out> {
  $R call({String? key, String? label, bool? icon});
  KeyHintCopyWith<$R2, $In, $Out2> $chain<$R2, $Out2>(Then<$Out2, $R2> t);
}

class _KeyHintCopyWithImpl<$R, $Out>
    extends ClassCopyWithBase<$R, KeyHint, $Out>
    implements KeyHintCopyWith<$R, KeyHint, $Out> {
  _KeyHintCopyWithImpl(super.value, super.then, super.then2);

  @override
  late final ClassMapperBase<KeyHint> $mapper =
      KeyHintMapper.ensureInitialized();
  @override
  $R call({String? key, String? label, bool? icon}) => $apply(
    FieldCopyWithData({
      if (key != null) #key: key,
      if (label != null) #label: label,
      if (icon != null) #icon: icon,
    }),
  );
  @override
  KeyHint $make(CopyWithData data) => KeyHint(
    data.get(#key, or: $value.key),
    data.get(#label, or: $value.label),
    icon: data.get(#icon, or: $value.icon),
  );

  @override
  KeyHintCopyWith<$R2, KeyHint, $Out2> $chain<$R2, $Out2>(Then<$Out2, $R2> t) =>
      _KeyHintCopyWithImpl<$R2, $Out2>($value, $cast, t);
}

