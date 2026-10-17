// coverage:ignore-file
// GENERATED CODE - DO NOT MODIFY BY HAND
// dart format off
// ignore_for_file: type=lint
// ignore_for_file: invalid_use_of_protected_member
// ignore_for_file: unused_element, unnecessary_cast, override_on_non_overriding_member
// ignore_for_file: strict_raw_type, inference_failure_on_untyped_parameter

part of 'tool_label.dart';

class LabelSpanMapper extends ClassMapperBase<LabelSpan> {
  LabelSpanMapper._();

  static LabelSpanMapper? _instance;
  static LabelSpanMapper ensureInitialized() {
    if (_instance == null) {
      MapperContainer.globals.use(_instance = LabelSpanMapper._());
    }
    return _instance!;
  }

  @override
  final String id = 'LabelSpan';

  static String _$text(LabelSpan v) => v.text;
  static const Field<LabelSpan, String> _f$text = Field('text', _$text);
  static SpanRole _$role(LabelSpan v) => v.role;
  static const Field<LabelSpan, SpanRole> _f$role = Field('role', _$role);

  @override
  final MappableFields<LabelSpan> fields = const {
    #text: _f$text,
    #role: _f$role,
  };

  static LabelSpan _instantiate(DecodingData data) {
    return LabelSpan(data.dec(_f$text), data.dec(_f$role));
  }

  @override
  final Function instantiate = _instantiate;

  static LabelSpan fromMap(Map<String, dynamic> map) {
    return ensureInitialized().decodeMap<LabelSpan>(map);
  }

  static LabelSpan fromJson(String json) {
    return ensureInitialized().decodeJson<LabelSpan>(json);
  }
}

mixin LabelSpanMappable {
  String toJson() {
    return LabelSpanMapper.ensureInitialized().encodeJson<LabelSpan>(
      this as LabelSpan,
    );
  }

  Map<String, dynamic> toMap() {
    return LabelSpanMapper.ensureInitialized().encodeMap<LabelSpan>(
      this as LabelSpan,
    );
  }

  LabelSpanCopyWith<LabelSpan, LabelSpan, LabelSpan> get copyWith =>
      _LabelSpanCopyWithImpl<LabelSpan, LabelSpan>(
        this as LabelSpan,
        $identity,
        $identity,
      );
  @override
  String toString() {
    return LabelSpanMapper.ensureInitialized().stringifyValue(
      this as LabelSpan,
    );
  }

  @override
  bool operator ==(Object other) {
    return LabelSpanMapper.ensureInitialized().equalsValue(
      this as LabelSpan,
      other,
    );
  }

  @override
  int get hashCode {
    return LabelSpanMapper.ensureInitialized().hashValue(this as LabelSpan);
  }
}

extension LabelSpanValueCopy<$R, $Out> on ObjectCopyWith<$R, LabelSpan, $Out> {
  LabelSpanCopyWith<$R, LabelSpan, $Out> get $asLabelSpan =>
      $base.as((v, t, t2) => _LabelSpanCopyWithImpl<$R, $Out>(v, t, t2));
}

abstract class LabelSpanCopyWith<$R, $In extends LabelSpan, $Out>
    implements ClassCopyWith<$R, $In, $Out> {
  $R call({String? text, SpanRole? role});
  LabelSpanCopyWith<$R2, $In, $Out2> $chain<$R2, $Out2>(Then<$Out2, $R2> t);
}

class _LabelSpanCopyWithImpl<$R, $Out>
    extends ClassCopyWithBase<$R, LabelSpan, $Out>
    implements LabelSpanCopyWith<$R, LabelSpan, $Out> {
  _LabelSpanCopyWithImpl(super.value, super.then, super.then2);

  @override
  late final ClassMapperBase<LabelSpan> $mapper =
      LabelSpanMapper.ensureInitialized();
  @override
  $R call({String? text, SpanRole? role}) => $apply(
    FieldCopyWithData({
      if (text != null) #text: text,
      if (role != null) #role: role,
    }),
  );
  @override
  LabelSpan $make(CopyWithData data) => LabelSpan(
    data.get(#text, or: $value.text),
    data.get(#role, or: $value.role),
  );

  @override
  LabelSpanCopyWith<$R2, LabelSpan, $Out2> $chain<$R2, $Out2>(
    Then<$Out2, $R2> t,
  ) => _LabelSpanCopyWithImpl<$R2, $Out2>($value, $cast, t);
}

