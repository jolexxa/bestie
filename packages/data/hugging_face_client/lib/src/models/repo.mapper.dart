// coverage:ignore-file
// GENERATED CODE - DO NOT MODIFY BY HAND
// dart format off
// ignore_for_file: type=lint
// ignore_for_file: invalid_use_of_protected_member
// ignore_for_file: unused_element, unnecessary_cast, override_on_non_overriding_member
// ignore_for_file: strict_raw_type, inference_failure_on_untyped_parameter

part of 'repo.dart';

class RepoIdMapper extends ClassMapperBase<RepoId> {
  RepoIdMapper._();

  static RepoIdMapper? _instance;
  static RepoIdMapper ensureInitialized() {
    if (_instance == null) {
      MapperContainer.globals.use(_instance = RepoIdMapper._());
    }
    return _instance!;
  }

  @override
  final String id = 'RepoId';

  static String _$namespace(RepoId v) => v.namespace;
  static const Field<RepoId, String> _f$namespace = Field(
    'namespace',
    _$namespace,
    mode: FieldMode.member,
  );
  static String _$name(RepoId v) => v.name;
  static const Field<RepoId, String> _f$name = Field(
    'name',
    _$name,
    mode: FieldMode.member,
  );

  @override
  final MappableFields<RepoId> fields = const {
    #namespace: _f$namespace,
    #name: _f$name,
  };

  static RepoId _instantiate(DecodingData data) {
    throw MapperException.missingConstructor('RepoId');
  }

  @override
  final Function instantiate = _instantiate;
}

mixin RepoIdMappable {
  @override
  String toString() {
    return RepoIdMapper.ensureInitialized().stringifyValue(this as RepoId);
  }

  @override
  bool operator ==(Object other) {
    return RepoIdMapper.ensureInitialized().equalsValue(this as RepoId, other);
  }

  @override
  int get hashCode {
    return RepoIdMapper.ensureInitialized().hashValue(this as RepoId);
  }
}

