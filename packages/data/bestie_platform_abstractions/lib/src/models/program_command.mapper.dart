// coverage:ignore-file
// GENERATED CODE - DO NOT MODIFY BY HAND
// dart format off
// ignore_for_file: type=lint
// ignore_for_file: invalid_use_of_protected_member
// ignore_for_file: unused_element, unnecessary_cast, override_on_non_overriding_member
// ignore_for_file: strict_raw_type, inference_failure_on_untyped_parameter

part of 'program_command.dart';

class ProgramCommandMapper extends ClassMapperBase<ProgramCommand> {
  ProgramCommandMapper._();

  static ProgramCommandMapper? _instance;
  static ProgramCommandMapper ensureInitialized() {
    if (_instance == null) {
      MapperContainer.globals.use(_instance = ProgramCommandMapper._());
    }
    return _instance!;
  }

  @override
  final String id = 'ProgramCommand';

  static String _$executable(ProgramCommand v) => v.executable;
  static const Field<ProgramCommand, String> _f$executable = Field(
    'executable',
    _$executable,
  );
  static List<String> _$arguments(ProgramCommand v) => v.arguments;
  static const Field<ProgramCommand, List<String>> _f$arguments = Field(
    'arguments',
    _$arguments,
    opt: true,
    def: const [],
  );

  @override
  final MappableFields<ProgramCommand> fields = const {
    #executable: _f$executable,
    #arguments: _f$arguments,
  };

  static ProgramCommand _instantiate(DecodingData data) {
    return ProgramCommand(
      executable: data.dec(_f$executable),
      arguments: data.dec(_f$arguments),
    );
  }

  @override
  final Function instantiate = _instantiate;

  static ProgramCommand fromMap(Map<String, dynamic> map) {
    return ensureInitialized().decodeMap<ProgramCommand>(map);
  }

  static ProgramCommand fromJson(String json) {
    return ensureInitialized().decodeJson<ProgramCommand>(json);
  }
}

mixin ProgramCommandMappable {
  String toJson() {
    return ProgramCommandMapper.ensureInitialized().encodeJson<ProgramCommand>(
      this as ProgramCommand,
    );
  }

  Map<String, dynamic> toMap() {
    return ProgramCommandMapper.ensureInitialized().encodeMap<ProgramCommand>(
      this as ProgramCommand,
    );
  }

  ProgramCommandCopyWith<ProgramCommand, ProgramCommand, ProgramCommand>
  get copyWith => _ProgramCommandCopyWithImpl<ProgramCommand, ProgramCommand>(
    this as ProgramCommand,
    $identity,
    $identity,
  );
  @override
  String toString() {
    return ProgramCommandMapper.ensureInitialized().stringifyValue(
      this as ProgramCommand,
    );
  }

  @override
  bool operator ==(Object other) {
    return ProgramCommandMapper.ensureInitialized().equalsValue(
      this as ProgramCommand,
      other,
    );
  }

  @override
  int get hashCode {
    return ProgramCommandMapper.ensureInitialized().hashValue(
      this as ProgramCommand,
    );
  }
}

extension ProgramCommandValueCopy<$R, $Out>
    on ObjectCopyWith<$R, ProgramCommand, $Out> {
  ProgramCommandCopyWith<$R, ProgramCommand, $Out> get $asProgramCommand =>
      $base.as((v, t, t2) => _ProgramCommandCopyWithImpl<$R, $Out>(v, t, t2));
}

abstract class ProgramCommandCopyWith<$R, $In extends ProgramCommand, $Out>
    implements ClassCopyWith<$R, $In, $Out> {
  ListCopyWith<$R, String, ObjectCopyWith<$R, String, String>> get arguments;
  $R call({String? executable, List<String>? arguments});
  ProgramCommandCopyWith<$R2, $In, $Out2> $chain<$R2, $Out2>(
    Then<$Out2, $R2> t,
  );
}

class _ProgramCommandCopyWithImpl<$R, $Out>
    extends ClassCopyWithBase<$R, ProgramCommand, $Out>
    implements ProgramCommandCopyWith<$R, ProgramCommand, $Out> {
  _ProgramCommandCopyWithImpl(super.value, super.then, super.then2);

  @override
  late final ClassMapperBase<ProgramCommand> $mapper =
      ProgramCommandMapper.ensureInitialized();
  @override
  ListCopyWith<$R, String, ObjectCopyWith<$R, String, String>> get arguments =>
      ListCopyWith(
        $value.arguments,
        (v, t) => ObjectCopyWith(v, $identity, t),
        (v) => call(arguments: v),
      );
  @override
  $R call({String? executable, List<String>? arguments}) => $apply(
    FieldCopyWithData({
      if (executable != null) #executable: executable,
      if (arguments != null) #arguments: arguments,
    }),
  );
  @override
  ProgramCommand $make(CopyWithData data) => ProgramCommand(
    executable: data.get(#executable, or: $value.executable),
    arguments: data.get(#arguments, or: $value.arguments),
  );

  @override
  ProgramCommandCopyWith<$R2, ProgramCommand, $Out2> $chain<$R2, $Out2>(
    Then<$Out2, $R2> t,
  ) => _ProgramCommandCopyWithImpl<$R2, $Out2>($value, $cast, t);
}

