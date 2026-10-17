// coverage:ignore-file
// GENERATED CODE - DO NOT MODIFY BY HAND
// dart format off
// ignore_for_file: type=lint
// ignore_for_file: invalid_use_of_protected_member
// ignore_for_file: unused_element, unnecessary_cast, override_on_non_overriding_member
// ignore_for_file: strict_raw_type, inference_failure_on_untyped_parameter

part of 'write_grants_forgotten.dart';

class WriteGrantsForgottenMapper extends ClassMapperBase<WriteGrantsForgotten> {
  WriteGrantsForgottenMapper._();

  static WriteGrantsForgottenMapper? _instance;
  static WriteGrantsForgottenMapper ensureInitialized() {
    if (_instance == null) {
      MapperContainer.globals.use(_instance = WriteGrantsForgottenMapper._());
    }
    return _instance!;
  }

  @override
  final String id = 'WriteGrantsForgotten';

  static List<String> _$directories(WriteGrantsForgotten v) => v.directories;
  static const Field<WriteGrantsForgotten, List<String>> _f$directories = Field(
    'directories',
    _$directories,
  );

  @override
  final MappableFields<WriteGrantsForgotten> fields = const {
    #directories: _f$directories,
  };

  static WriteGrantsForgotten _instantiate(DecodingData data) {
    return WriteGrantsForgotten(directories: data.dec(_f$directories));
  }

  @override
  final Function instantiate = _instantiate;

  static WriteGrantsForgotten fromMap(Map<String, dynamic> map) {
    return ensureInitialized().decodeMap<WriteGrantsForgotten>(map);
  }

  static WriteGrantsForgotten fromJson(String json) {
    return ensureInitialized().decodeJson<WriteGrantsForgotten>(json);
  }
}

mixin WriteGrantsForgottenMappable {
  String toJson() {
    return WriteGrantsForgottenMapper.ensureInitialized()
        .encodeJson<WriteGrantsForgotten>(this as WriteGrantsForgotten);
  }

  Map<String, dynamic> toMap() {
    return WriteGrantsForgottenMapper.ensureInitialized()
        .encodeMap<WriteGrantsForgotten>(this as WriteGrantsForgotten);
  }

  WriteGrantsForgottenCopyWith<
    WriteGrantsForgotten,
    WriteGrantsForgotten,
    WriteGrantsForgotten
  >
  get copyWith =>
      _WriteGrantsForgottenCopyWithImpl<
        WriteGrantsForgotten,
        WriteGrantsForgotten
      >(this as WriteGrantsForgotten, $identity, $identity);
  @override
  String toString() {
    return WriteGrantsForgottenMapper.ensureInitialized().stringifyValue(
      this as WriteGrantsForgotten,
    );
  }

  @override
  bool operator ==(Object other) {
    return WriteGrantsForgottenMapper.ensureInitialized().equalsValue(
      this as WriteGrantsForgotten,
      other,
    );
  }

  @override
  int get hashCode {
    return WriteGrantsForgottenMapper.ensureInitialized().hashValue(
      this as WriteGrantsForgotten,
    );
  }
}

extension WriteGrantsForgottenValueCopy<$R, $Out>
    on ObjectCopyWith<$R, WriteGrantsForgotten, $Out> {
  WriteGrantsForgottenCopyWith<$R, WriteGrantsForgotten, $Out>
  get $asWriteGrantsForgotten => $base.as(
    (v, t, t2) => _WriteGrantsForgottenCopyWithImpl<$R, $Out>(v, t, t2),
  );
}

abstract class WriteGrantsForgottenCopyWith<
  $R,
  $In extends WriteGrantsForgotten,
  $Out
>
    implements ClassCopyWith<$R, $In, $Out> {
  ListCopyWith<$R, String, ObjectCopyWith<$R, String, String>> get directories;
  $R call({List<String>? directories});
  WriteGrantsForgottenCopyWith<$R2, $In, $Out2> $chain<$R2, $Out2>(
    Then<$Out2, $R2> t,
  );
}

class _WriteGrantsForgottenCopyWithImpl<$R, $Out>
    extends ClassCopyWithBase<$R, WriteGrantsForgotten, $Out>
    implements WriteGrantsForgottenCopyWith<$R, WriteGrantsForgotten, $Out> {
  _WriteGrantsForgottenCopyWithImpl(super.value, super.then, super.then2);

  @override
  late final ClassMapperBase<WriteGrantsForgotten> $mapper =
      WriteGrantsForgottenMapper.ensureInitialized();
  @override
  ListCopyWith<$R, String, ObjectCopyWith<$R, String, String>>
  get directories => ListCopyWith(
    $value.directories,
    (v, t) => ObjectCopyWith(v, $identity, t),
    (v) => call(directories: v),
  );
  @override
  $R call({List<String>? directories}) => $apply(
    FieldCopyWithData({if (directories != null) #directories: directories}),
  );
  @override
  WriteGrantsForgotten $make(CopyWithData data) => WriteGrantsForgotten(
    directories: data.get(#directories, or: $value.directories),
  );

  @override
  WriteGrantsForgottenCopyWith<$R2, WriteGrantsForgotten, $Out2>
  $chain<$R2, $Out2>(Then<$Out2, $R2> t) =>
      _WriteGrantsForgottenCopyWithImpl<$R2, $Out2>($value, $cast, t);
}

