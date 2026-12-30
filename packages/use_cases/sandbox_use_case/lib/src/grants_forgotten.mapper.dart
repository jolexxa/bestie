// coverage:ignore-file
// GENERATED CODE - DO NOT MODIFY BY HAND
// dart format off
// ignore_for_file: type=lint
// ignore_for_file: invalid_use_of_protected_member
// ignore_for_file: unused_element, unnecessary_cast, override_on_non_overriding_member
// ignore_for_file: strict_raw_type, inference_failure_on_untyped_parameter

part of 'grants_forgotten.dart';

class GrantsForgottenMapper extends ClassMapperBase<GrantsForgotten> {
  GrantsForgottenMapper._();

  static GrantsForgottenMapper? _instance;
  static GrantsForgottenMapper ensureInitialized() {
    if (_instance == null) {
      MapperContainer.globals.use(_instance = GrantsForgottenMapper._());
    }
    return _instance!;
  }

  @override
  final String id = 'GrantsForgotten';

  static List<String> _$paths(GrantsForgotten v) => v.paths;
  static const Field<GrantsForgotten, List<String>> _f$paths = Field(
    'paths',
    _$paths,
  );
  static AccessMode _$mode(GrantsForgotten v) => v.mode;
  static const Field<GrantsForgotten, AccessMode> _f$mode = Field(
    'mode',
    _$mode,
    opt: true,
    def: AccessMode.write,
  );

  @override
  final MappableFields<GrantsForgotten> fields = const {
    #paths: _f$paths,
    #mode: _f$mode,
  };

  static GrantsForgotten _instantiate(DecodingData data) {
    return GrantsForgotten(paths: data.dec(_f$paths), mode: data.dec(_f$mode));
  }

  @override
  final Function instantiate = _instantiate;

  static GrantsForgotten fromMap(Map<String, dynamic> map) {
    return ensureInitialized().decodeMap<GrantsForgotten>(map);
  }

  static GrantsForgotten fromJson(String json) {
    return ensureInitialized().decodeJson<GrantsForgotten>(json);
  }
}

mixin GrantsForgottenMappable {
  String toJson() {
    return GrantsForgottenMapper.ensureInitialized()
        .encodeJson<GrantsForgotten>(this as GrantsForgotten);
  }

  Map<String, dynamic> toMap() {
    return GrantsForgottenMapper.ensureInitialized().encodeMap<GrantsForgotten>(
      this as GrantsForgotten,
    );
  }

  GrantsForgottenCopyWith<GrantsForgotten, GrantsForgotten, GrantsForgotten>
  get copyWith =>
      _GrantsForgottenCopyWithImpl<GrantsForgotten, GrantsForgotten>(
        this as GrantsForgotten,
        $identity,
        $identity,
      );
  @override
  String toString() {
    return GrantsForgottenMapper.ensureInitialized().stringifyValue(
      this as GrantsForgotten,
    );
  }

  @override
  bool operator ==(Object other) {
    return GrantsForgottenMapper.ensureInitialized().equalsValue(
      this as GrantsForgotten,
      other,
    );
  }

  @override
  int get hashCode {
    return GrantsForgottenMapper.ensureInitialized().hashValue(
      this as GrantsForgotten,
    );
  }
}

extension GrantsForgottenValueCopy<$R, $Out>
    on ObjectCopyWith<$R, GrantsForgotten, $Out> {
  GrantsForgottenCopyWith<$R, GrantsForgotten, $Out> get $asGrantsForgotten =>
      $base.as((v, t, t2) => _GrantsForgottenCopyWithImpl<$R, $Out>(v, t, t2));
}

abstract class GrantsForgottenCopyWith<$R, $In extends GrantsForgotten, $Out>
    implements ClassCopyWith<$R, $In, $Out> {
  ListCopyWith<$R, String, ObjectCopyWith<$R, String, String>> get paths;
  $R call({List<String>? paths, AccessMode? mode});
  GrantsForgottenCopyWith<$R2, $In, $Out2> $chain<$R2, $Out2>(
    Then<$Out2, $R2> t,
  );
}

class _GrantsForgottenCopyWithImpl<$R, $Out>
    extends ClassCopyWithBase<$R, GrantsForgotten, $Out>
    implements GrantsForgottenCopyWith<$R, GrantsForgotten, $Out> {
  _GrantsForgottenCopyWithImpl(super.value, super.then, super.then2);

  @override
  late final ClassMapperBase<GrantsForgotten> $mapper =
      GrantsForgottenMapper.ensureInitialized();
  @override
  ListCopyWith<$R, String, ObjectCopyWith<$R, String, String>> get paths =>
      ListCopyWith(
        $value.paths,
        (v, t) => ObjectCopyWith(v, $identity, t),
        (v) => call(paths: v),
      );
  @override
  $R call({List<String>? paths, AccessMode? mode}) => $apply(
    FieldCopyWithData({
      if (paths != null) #paths: paths,
      if (mode != null) #mode: mode,
    }),
  );
  @override
  GrantsForgotten $make(CopyWithData data) => GrantsForgotten(
    paths: data.get(#paths, or: $value.paths),
    mode: data.get(#mode, or: $value.mode),
  );

  @override
  GrantsForgottenCopyWith<$R2, GrantsForgotten, $Out2> $chain<$R2, $Out2>(
    Then<$Out2, $R2> t,
  ) => _GrantsForgottenCopyWithImpl<$R2, $Out2>($value, $cast, t);
}

