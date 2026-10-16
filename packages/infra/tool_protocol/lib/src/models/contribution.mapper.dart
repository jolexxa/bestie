// coverage:ignore-file
// GENERATED CODE - DO NOT MODIFY BY HAND
// dart format off
// ignore_for_file: type=lint
// ignore_for_file: invalid_use_of_protected_member
// ignore_for_file: unused_element, unnecessary_cast, override_on_non_overriding_member
// ignore_for_file: strict_raw_type, inference_failure_on_untyped_parameter

part of 'contribution.dart';

class ContributionMapper extends ClassMapperBase<Contribution> {
  ContributionMapper._();

  static ContributionMapper? _instance;
  static ContributionMapper ensureInitialized() {
    if (_instance == null) {
      MapperContainer.globals.use(_instance = ContributionMapper._());
      SourceContributionMapper.ensureInitialized();
      RecordContributionMapper.ensureInitialized();
      ExitContributionMapper.ensureInitialized();
    }
    return _instance!;
  }

  @override
  final String id = 'Contribution';

  @override
  final MappableFields<Contribution> fields = const {};

  static Contribution _instantiate(DecodingData data) {
    throw MapperException.missingSubclass(
      'Contribution',
      'type',
      '${data.value['type']}',
    );
  }

  @override
  final Function instantiate = _instantiate;

  static Contribution fromMap(Map<String, dynamic> map) {
    return ensureInitialized().decodeMap<Contribution>(map);
  }

  static Contribution fromJson(String json) {
    return ensureInitialized().decodeJson<Contribution>(json);
  }
}

mixin ContributionMappable {
  String toJson();
  Map<String, dynamic> toMap();
  ContributionCopyWith<Contribution, Contribution, Contribution> get copyWith;
}

abstract class ContributionCopyWith<$R, $In extends Contribution, $Out>
    implements ClassCopyWith<$R, $In, $Out> {
  $R call();
  ContributionCopyWith<$R2, $In, $Out2> $chain<$R2, $Out2>(Then<$Out2, $R2> t);
}

class SourceContributionMapper extends SubClassMapperBase<SourceContribution> {
  SourceContributionMapper._();

  static SourceContributionMapper? _instance;
  static SourceContributionMapper ensureInitialized() {
    if (_instance == null) {
      MapperContainer.globals.use(_instance = SourceContributionMapper._());
      ContributionMapper.ensureInitialized().addSubMapper(_instance!);
    }
    return _instance!;
  }

  @override
  final String id = 'SourceContribution';

  static String _$url(SourceContribution v) => v.url;
  static const Field<SourceContribution, String> _f$url = Field('url', _$url);
  static String? _$title(SourceContribution v) => v.title;
  static const Field<SourceContribution, String> _f$title = Field(
    'title',
    _$title,
    opt: true,
  );

  @override
  final MappableFields<SourceContribution> fields = const {
    #url: _f$url,
    #title: _f$title,
  };

  @override
  final String discriminatorKey = 'type';
  @override
  final dynamic discriminatorValue = 'source';
  @override
  late final ClassMapperBase superMapper =
      ContributionMapper.ensureInitialized();

  static SourceContribution _instantiate(DecodingData data) {
    return SourceContribution(url: data.dec(_f$url), title: data.dec(_f$title));
  }

  @override
  final Function instantiate = _instantiate;

  static SourceContribution fromMap(Map<String, dynamic> map) {
    return ensureInitialized().decodeMap<SourceContribution>(map);
  }

  static SourceContribution fromJson(String json) {
    return ensureInitialized().decodeJson<SourceContribution>(json);
  }
}

mixin SourceContributionMappable {
  String toJson() {
    return SourceContributionMapper.ensureInitialized()
        .encodeJson<SourceContribution>(this as SourceContribution);
  }

  Map<String, dynamic> toMap() {
    return SourceContributionMapper.ensureInitialized()
        .encodeMap<SourceContribution>(this as SourceContribution);
  }

  SourceContributionCopyWith<
    SourceContribution,
    SourceContribution,
    SourceContribution
  >
  get copyWith =>
      _SourceContributionCopyWithImpl<SourceContribution, SourceContribution>(
        this as SourceContribution,
        $identity,
        $identity,
      );
  @override
  String toString() {
    return SourceContributionMapper.ensureInitialized().stringifyValue(
      this as SourceContribution,
    );
  }

  @override
  bool operator ==(Object other) {
    return SourceContributionMapper.ensureInitialized().equalsValue(
      this as SourceContribution,
      other,
    );
  }

  @override
  int get hashCode {
    return SourceContributionMapper.ensureInitialized().hashValue(
      this as SourceContribution,
    );
  }
}

extension SourceContributionValueCopy<$R, $Out>
    on ObjectCopyWith<$R, SourceContribution, $Out> {
  SourceContributionCopyWith<$R, SourceContribution, $Out>
  get $asSourceContribution => $base.as(
    (v, t, t2) => _SourceContributionCopyWithImpl<$R, $Out>(v, t, t2),
  );
}

abstract class SourceContributionCopyWith<
  $R,
  $In extends SourceContribution,
  $Out
>
    implements ContributionCopyWith<$R, $In, $Out> {
  @override
  $R call({String? url, String? title});
  SourceContributionCopyWith<$R2, $In, $Out2> $chain<$R2, $Out2>(
    Then<$Out2, $R2> t,
  );
}

class _SourceContributionCopyWithImpl<$R, $Out>
    extends ClassCopyWithBase<$R, SourceContribution, $Out>
    implements SourceContributionCopyWith<$R, SourceContribution, $Out> {
  _SourceContributionCopyWithImpl(super.value, super.then, super.then2);

  @override
  late final ClassMapperBase<SourceContribution> $mapper =
      SourceContributionMapper.ensureInitialized();
  @override
  $R call({String? url, Object? title = $none}) => $apply(
    FieldCopyWithData({
      if (url != null) #url: url,
      if (title != $none) #title: title,
    }),
  );
  @override
  SourceContribution $make(CopyWithData data) => SourceContribution(
    url: data.get(#url, or: $value.url),
    title: data.get(#title, or: $value.title),
  );

  @override
  SourceContributionCopyWith<$R2, SourceContribution, $Out2> $chain<$R2, $Out2>(
    Then<$Out2, $R2> t,
  ) => _SourceContributionCopyWithImpl<$R2, $Out2>($value, $cast, t);
}

class RecordContributionMapper extends SubClassMapperBase<RecordContribution> {
  RecordContributionMapper._();

  static RecordContributionMapper? _instance;
  static RecordContributionMapper ensureInitialized() {
    if (_instance == null) {
      MapperContainer.globals.use(_instance = RecordContributionMapper._());
      ContributionMapper.ensureInitialized().addSubMapper(_instance!);
      DiffContributionMapper.ensureInitialized();
      CreatedFileContributionMapper.ensureInitialized();
      StoredOutputContributionMapper.ensureInitialized();
    }
    return _instance!;
  }

  @override
  final String id = 'RecordContribution';

  static int _$lines(RecordContribution v) => v.lines;
  static const Field<RecordContribution, int> _f$lines = Field(
    'lines',
    _$lines,
  );
  static int _$chars(RecordContribution v) => v.chars;
  static const Field<RecordContribution, int> _f$chars = Field(
    'chars',
    _$chars,
  );

  @override
  final MappableFields<RecordContribution> fields = const {
    #lines: _f$lines,
    #chars: _f$chars,
  };

  @override
  final String discriminatorKey = 'type';
  @override
  final dynamic discriminatorValue = 'RecordContribution';
  @override
  late final ClassMapperBase superMapper =
      ContributionMapper.ensureInitialized();

  static RecordContribution _instantiate(DecodingData data) {
    throw MapperException.missingSubclass(
      'RecordContribution',
      'type',
      '${data.value['type']}',
    );
  }

  @override
  final Function instantiate = _instantiate;

  static RecordContribution fromMap(Map<String, dynamic> map) {
    return ensureInitialized().decodeMap<RecordContribution>(map);
  }

  static RecordContribution fromJson(String json) {
    return ensureInitialized().decodeJson<RecordContribution>(json);
  }
}

mixin RecordContributionMappable {
  String toJson();
  Map<String, dynamic> toMap();
  RecordContributionCopyWith<
    RecordContribution,
    RecordContribution,
    RecordContribution
  >
  get copyWith;
}

abstract class RecordContributionCopyWith<
  $R,
  $In extends RecordContribution,
  $Out
>
    implements ContributionCopyWith<$R, $In, $Out> {
  @override
  $R call({int? lines, int? chars});
  RecordContributionCopyWith<$R2, $In, $Out2> $chain<$R2, $Out2>(
    Then<$Out2, $R2> t,
  );
}

class DiffContributionMapper extends SubClassMapperBase<DiffContribution> {
  DiffContributionMapper._();

  static DiffContributionMapper? _instance;
  static DiffContributionMapper ensureInitialized() {
    if (_instance == null) {
      MapperContainer.globals.use(_instance = DiffContributionMapper._());
      RecordContributionMapper.ensureInitialized().addSubMapper(_instance!);
    }
    return _instance!;
  }

  @override
  final String id = 'DiffContribution';

  static String _$path(DiffContribution v) => v.path;
  static const Field<DiffContribution, String> _f$path = Field('path', _$path);
  static int _$lines(DiffContribution v) => v.lines;
  static const Field<DiffContribution, int> _f$lines = Field('lines', _$lines);
  static int _$chars(DiffContribution v) => v.chars;
  static const Field<DiffContribution, int> _f$chars = Field('chars', _$chars);
  static int _$added(DiffContribution v) => v.added;
  static const Field<DiffContribution, int> _f$added = Field('added', _$added);
  static int _$removed(DiffContribution v) => v.removed;
  static const Field<DiffContribution, int> _f$removed = Field(
    'removed',
    _$removed,
  );

  @override
  final MappableFields<DiffContribution> fields = const {
    #path: _f$path,
    #lines: _f$lines,
    #chars: _f$chars,
    #added: _f$added,
    #removed: _f$removed,
  };

  @override
  final String discriminatorKey = 'type';
  @override
  final dynamic discriminatorValue = 'diff';
  @override
  late final ClassMapperBase superMapper =
      RecordContributionMapper.ensureInitialized();

  static DiffContribution _instantiate(DecodingData data) {
    return DiffContribution(
      path: data.dec(_f$path),
      lines: data.dec(_f$lines),
      chars: data.dec(_f$chars),
      added: data.dec(_f$added),
      removed: data.dec(_f$removed),
    );
  }

  @override
  final Function instantiate = _instantiate;

  static DiffContribution fromMap(Map<String, dynamic> map) {
    return ensureInitialized().decodeMap<DiffContribution>(map);
  }

  static DiffContribution fromJson(String json) {
    return ensureInitialized().decodeJson<DiffContribution>(json);
  }
}

mixin DiffContributionMappable {
  String toJson() {
    return DiffContributionMapper.ensureInitialized()
        .encodeJson<DiffContribution>(this as DiffContribution);
  }

  Map<String, dynamic> toMap() {
    return DiffContributionMapper.ensureInitialized()
        .encodeMap<DiffContribution>(this as DiffContribution);
  }

  DiffContributionCopyWith<DiffContribution, DiffContribution, DiffContribution>
  get copyWith =>
      _DiffContributionCopyWithImpl<DiffContribution, DiffContribution>(
        this as DiffContribution,
        $identity,
        $identity,
      );
  @override
  String toString() {
    return DiffContributionMapper.ensureInitialized().stringifyValue(
      this as DiffContribution,
    );
  }

  @override
  bool operator ==(Object other) {
    return DiffContributionMapper.ensureInitialized().equalsValue(
      this as DiffContribution,
      other,
    );
  }

  @override
  int get hashCode {
    return DiffContributionMapper.ensureInitialized().hashValue(
      this as DiffContribution,
    );
  }
}

extension DiffContributionValueCopy<$R, $Out>
    on ObjectCopyWith<$R, DiffContribution, $Out> {
  DiffContributionCopyWith<$R, DiffContribution, $Out>
  get $asDiffContribution =>
      $base.as((v, t, t2) => _DiffContributionCopyWithImpl<$R, $Out>(v, t, t2));
}

abstract class DiffContributionCopyWith<$R, $In extends DiffContribution, $Out>
    implements RecordContributionCopyWith<$R, $In, $Out> {
  @override
  $R call({String? path, int? lines, int? chars, int? added, int? removed});
  DiffContributionCopyWith<$R2, $In, $Out2> $chain<$R2, $Out2>(
    Then<$Out2, $R2> t,
  );
}

class _DiffContributionCopyWithImpl<$R, $Out>
    extends ClassCopyWithBase<$R, DiffContribution, $Out>
    implements DiffContributionCopyWith<$R, DiffContribution, $Out> {
  _DiffContributionCopyWithImpl(super.value, super.then, super.then2);

  @override
  late final ClassMapperBase<DiffContribution> $mapper =
      DiffContributionMapper.ensureInitialized();
  @override
  $R call({String? path, int? lines, int? chars, int? added, int? removed}) =>
      $apply(
        FieldCopyWithData({
          if (path != null) #path: path,
          if (lines != null) #lines: lines,
          if (chars != null) #chars: chars,
          if (added != null) #added: added,
          if (removed != null) #removed: removed,
        }),
      );
  @override
  DiffContribution $make(CopyWithData data) => DiffContribution(
    path: data.get(#path, or: $value.path),
    lines: data.get(#lines, or: $value.lines),
    chars: data.get(#chars, or: $value.chars),
    added: data.get(#added, or: $value.added),
    removed: data.get(#removed, or: $value.removed),
  );

  @override
  DiffContributionCopyWith<$R2, DiffContribution, $Out2> $chain<$R2, $Out2>(
    Then<$Out2, $R2> t,
  ) => _DiffContributionCopyWithImpl<$R2, $Out2>($value, $cast, t);
}

class CreatedFileContributionMapper
    extends SubClassMapperBase<CreatedFileContribution> {
  CreatedFileContributionMapper._();

  static CreatedFileContributionMapper? _instance;
  static CreatedFileContributionMapper ensureInitialized() {
    if (_instance == null) {
      MapperContainer.globals.use(
        _instance = CreatedFileContributionMapper._(),
      );
      RecordContributionMapper.ensureInitialized().addSubMapper(_instance!);
    }
    return _instance!;
  }

  @override
  final String id = 'CreatedFileContribution';

  static String _$path(CreatedFileContribution v) => v.path;
  static const Field<CreatedFileContribution, String> _f$path = Field(
    'path',
    _$path,
  );
  static int _$lines(CreatedFileContribution v) => v.lines;
  static const Field<CreatedFileContribution, int> _f$lines = Field(
    'lines',
    _$lines,
  );
  static int _$chars(CreatedFileContribution v) => v.chars;
  static const Field<CreatedFileContribution, int> _f$chars = Field(
    'chars',
    _$chars,
  );

  @override
  final MappableFields<CreatedFileContribution> fields = const {
    #path: _f$path,
    #lines: _f$lines,
    #chars: _f$chars,
  };

  @override
  final String discriminatorKey = 'type';
  @override
  final dynamic discriminatorValue = 'created';
  @override
  late final ClassMapperBase superMapper =
      RecordContributionMapper.ensureInitialized();

  static CreatedFileContribution _instantiate(DecodingData data) {
    return CreatedFileContribution(
      path: data.dec(_f$path),
      lines: data.dec(_f$lines),
      chars: data.dec(_f$chars),
    );
  }

  @override
  final Function instantiate = _instantiate;

  static CreatedFileContribution fromMap(Map<String, dynamic> map) {
    return ensureInitialized().decodeMap<CreatedFileContribution>(map);
  }

  static CreatedFileContribution fromJson(String json) {
    return ensureInitialized().decodeJson<CreatedFileContribution>(json);
  }
}

mixin CreatedFileContributionMappable {
  String toJson() {
    return CreatedFileContributionMapper.ensureInitialized()
        .encodeJson<CreatedFileContribution>(this as CreatedFileContribution);
  }

  Map<String, dynamic> toMap() {
    return CreatedFileContributionMapper.ensureInitialized()
        .encodeMap<CreatedFileContribution>(this as CreatedFileContribution);
  }

  CreatedFileContributionCopyWith<
    CreatedFileContribution,
    CreatedFileContribution,
    CreatedFileContribution
  >
  get copyWith =>
      _CreatedFileContributionCopyWithImpl<
        CreatedFileContribution,
        CreatedFileContribution
      >(this as CreatedFileContribution, $identity, $identity);
  @override
  String toString() {
    return CreatedFileContributionMapper.ensureInitialized().stringifyValue(
      this as CreatedFileContribution,
    );
  }

  @override
  bool operator ==(Object other) {
    return CreatedFileContributionMapper.ensureInitialized().equalsValue(
      this as CreatedFileContribution,
      other,
    );
  }

  @override
  int get hashCode {
    return CreatedFileContributionMapper.ensureInitialized().hashValue(
      this as CreatedFileContribution,
    );
  }
}

extension CreatedFileContributionValueCopy<$R, $Out>
    on ObjectCopyWith<$R, CreatedFileContribution, $Out> {
  CreatedFileContributionCopyWith<$R, CreatedFileContribution, $Out>
  get $asCreatedFileContribution => $base.as(
    (v, t, t2) => _CreatedFileContributionCopyWithImpl<$R, $Out>(v, t, t2),
  );
}

abstract class CreatedFileContributionCopyWith<
  $R,
  $In extends CreatedFileContribution,
  $Out
>
    implements RecordContributionCopyWith<$R, $In, $Out> {
  @override
  $R call({String? path, int? lines, int? chars});
  CreatedFileContributionCopyWith<$R2, $In, $Out2> $chain<$R2, $Out2>(
    Then<$Out2, $R2> t,
  );
}

class _CreatedFileContributionCopyWithImpl<$R, $Out>
    extends ClassCopyWithBase<$R, CreatedFileContribution, $Out>
    implements
        CreatedFileContributionCopyWith<$R, CreatedFileContribution, $Out> {
  _CreatedFileContributionCopyWithImpl(super.value, super.then, super.then2);

  @override
  late final ClassMapperBase<CreatedFileContribution> $mapper =
      CreatedFileContributionMapper.ensureInitialized();
  @override
  $R call({String? path, int? lines, int? chars}) => $apply(
    FieldCopyWithData({
      if (path != null) #path: path,
      if (lines != null) #lines: lines,
      if (chars != null) #chars: chars,
    }),
  );
  @override
  CreatedFileContribution $make(CopyWithData data) => CreatedFileContribution(
    path: data.get(#path, or: $value.path),
    lines: data.get(#lines, or: $value.lines),
    chars: data.get(#chars, or: $value.chars),
  );

  @override
  CreatedFileContributionCopyWith<$R2, CreatedFileContribution, $Out2>
  $chain<$R2, $Out2>(Then<$Out2, $R2> t) =>
      _CreatedFileContributionCopyWithImpl<$R2, $Out2>($value, $cast, t);
}

class StoredOutputContributionMapper
    extends SubClassMapperBase<StoredOutputContribution> {
  StoredOutputContributionMapper._();

  static StoredOutputContributionMapper? _instance;
  static StoredOutputContributionMapper ensureInitialized() {
    if (_instance == null) {
      MapperContainer.globals.use(
        _instance = StoredOutputContributionMapper._(),
      );
      RecordContributionMapper.ensureInitialized().addSubMapper(_instance!);
    }
    return _instance!;
  }

  @override
  final String id = 'StoredOutputContribution';

  static String _$summary(StoredOutputContribution v) => v.summary;
  static const Field<StoredOutputContribution, String> _f$summary = Field(
    'summary',
    _$summary,
  );
  static int _$lines(StoredOutputContribution v) => v.lines;
  static const Field<StoredOutputContribution, int> _f$lines = Field(
    'lines',
    _$lines,
  );
  static int _$chars(StoredOutputContribution v) => v.chars;
  static const Field<StoredOutputContribution, int> _f$chars = Field(
    'chars',
    _$chars,
  );

  @override
  final MappableFields<StoredOutputContribution> fields = const {
    #summary: _f$summary,
    #lines: _f$lines,
    #chars: _f$chars,
  };

  @override
  final String discriminatorKey = 'type';
  @override
  final dynamic discriminatorValue = 'stored';
  @override
  late final ClassMapperBase superMapper =
      RecordContributionMapper.ensureInitialized();

  static StoredOutputContribution _instantiate(DecodingData data) {
    return StoredOutputContribution(
      summary: data.dec(_f$summary),
      lines: data.dec(_f$lines),
      chars: data.dec(_f$chars),
    );
  }

  @override
  final Function instantiate = _instantiate;

  static StoredOutputContribution fromMap(Map<String, dynamic> map) {
    return ensureInitialized().decodeMap<StoredOutputContribution>(map);
  }

  static StoredOutputContribution fromJson(String json) {
    return ensureInitialized().decodeJson<StoredOutputContribution>(json);
  }
}

mixin StoredOutputContributionMappable {
  String toJson() {
    return StoredOutputContributionMapper.ensureInitialized()
        .encodeJson<StoredOutputContribution>(this as StoredOutputContribution);
  }

  Map<String, dynamic> toMap() {
    return StoredOutputContributionMapper.ensureInitialized()
        .encodeMap<StoredOutputContribution>(this as StoredOutputContribution);
  }

  StoredOutputContributionCopyWith<
    StoredOutputContribution,
    StoredOutputContribution,
    StoredOutputContribution
  >
  get copyWith =>
      _StoredOutputContributionCopyWithImpl<
        StoredOutputContribution,
        StoredOutputContribution
      >(this as StoredOutputContribution, $identity, $identity);
  @override
  String toString() {
    return StoredOutputContributionMapper.ensureInitialized().stringifyValue(
      this as StoredOutputContribution,
    );
  }

  @override
  bool operator ==(Object other) {
    return StoredOutputContributionMapper.ensureInitialized().equalsValue(
      this as StoredOutputContribution,
      other,
    );
  }

  @override
  int get hashCode {
    return StoredOutputContributionMapper.ensureInitialized().hashValue(
      this as StoredOutputContribution,
    );
  }
}

extension StoredOutputContributionValueCopy<$R, $Out>
    on ObjectCopyWith<$R, StoredOutputContribution, $Out> {
  StoredOutputContributionCopyWith<$R, StoredOutputContribution, $Out>
  get $asStoredOutputContribution => $base.as(
    (v, t, t2) => _StoredOutputContributionCopyWithImpl<$R, $Out>(v, t, t2),
  );
}

abstract class StoredOutputContributionCopyWith<
  $R,
  $In extends StoredOutputContribution,
  $Out
>
    implements RecordContributionCopyWith<$R, $In, $Out> {
  @override
  $R call({String? summary, int? lines, int? chars});
  StoredOutputContributionCopyWith<$R2, $In, $Out2> $chain<$R2, $Out2>(
    Then<$Out2, $R2> t,
  );
}

class _StoredOutputContributionCopyWithImpl<$R, $Out>
    extends ClassCopyWithBase<$R, StoredOutputContribution, $Out>
    implements
        StoredOutputContributionCopyWith<$R, StoredOutputContribution, $Out> {
  _StoredOutputContributionCopyWithImpl(super.value, super.then, super.then2);

  @override
  late final ClassMapperBase<StoredOutputContribution> $mapper =
      StoredOutputContributionMapper.ensureInitialized();
  @override
  $R call({String? summary, int? lines, int? chars}) => $apply(
    FieldCopyWithData({
      if (summary != null) #summary: summary,
      if (lines != null) #lines: lines,
      if (chars != null) #chars: chars,
    }),
  );
  @override
  StoredOutputContribution $make(CopyWithData data) => StoredOutputContribution(
    summary: data.get(#summary, or: $value.summary),
    lines: data.get(#lines, or: $value.lines),
    chars: data.get(#chars, or: $value.chars),
  );

  @override
  StoredOutputContributionCopyWith<$R2, StoredOutputContribution, $Out2>
  $chain<$R2, $Out2>(Then<$Out2, $R2> t) =>
      _StoredOutputContributionCopyWithImpl<$R2, $Out2>($value, $cast, t);
}

class ExitContributionMapper extends SubClassMapperBase<ExitContribution> {
  ExitContributionMapper._();

  static ExitContributionMapper? _instance;
  static ExitContributionMapper ensureInitialized() {
    if (_instance == null) {
      MapperContainer.globals.use(_instance = ExitContributionMapper._());
      ContributionMapper.ensureInitialized().addSubMapper(_instance!);
      ExitStatusMapper.ensureInitialized();
    }
    return _instance!;
  }

  @override
  final String id = 'ExitContribution';

  static ExitStatus _$status(ExitContribution v) => v.status;
  static const Field<ExitContribution, ExitStatus> _f$status = Field(
    'status',
    _$status,
  );

  @override
  final MappableFields<ExitContribution> fields = const {#status: _f$status};

  @override
  final String discriminatorKey = 'type';
  @override
  final dynamic discriminatorValue = 'exit';
  @override
  late final ClassMapperBase superMapper =
      ContributionMapper.ensureInitialized();

  static ExitContribution _instantiate(DecodingData data) {
    return ExitContribution(status: data.dec(_f$status));
  }

  @override
  final Function instantiate = _instantiate;

  static ExitContribution fromMap(Map<String, dynamic> map) {
    return ensureInitialized().decodeMap<ExitContribution>(map);
  }

  static ExitContribution fromJson(String json) {
    return ensureInitialized().decodeJson<ExitContribution>(json);
  }
}

mixin ExitContributionMappable {
  String toJson() {
    return ExitContributionMapper.ensureInitialized()
        .encodeJson<ExitContribution>(this as ExitContribution);
  }

  Map<String, dynamic> toMap() {
    return ExitContributionMapper.ensureInitialized()
        .encodeMap<ExitContribution>(this as ExitContribution);
  }

  ExitContributionCopyWith<ExitContribution, ExitContribution, ExitContribution>
  get copyWith =>
      _ExitContributionCopyWithImpl<ExitContribution, ExitContribution>(
        this as ExitContribution,
        $identity,
        $identity,
      );
  @override
  String toString() {
    return ExitContributionMapper.ensureInitialized().stringifyValue(
      this as ExitContribution,
    );
  }

  @override
  bool operator ==(Object other) {
    return ExitContributionMapper.ensureInitialized().equalsValue(
      this as ExitContribution,
      other,
    );
  }

  @override
  int get hashCode {
    return ExitContributionMapper.ensureInitialized().hashValue(
      this as ExitContribution,
    );
  }
}

extension ExitContributionValueCopy<$R, $Out>
    on ObjectCopyWith<$R, ExitContribution, $Out> {
  ExitContributionCopyWith<$R, ExitContribution, $Out>
  get $asExitContribution =>
      $base.as((v, t, t2) => _ExitContributionCopyWithImpl<$R, $Out>(v, t, t2));
}

abstract class ExitContributionCopyWith<$R, $In extends ExitContribution, $Out>
    implements ContributionCopyWith<$R, $In, $Out> {
  ExitStatusCopyWith<$R, ExitStatus, ExitStatus> get status;
  @override
  $R call({ExitStatus? status});
  ExitContributionCopyWith<$R2, $In, $Out2> $chain<$R2, $Out2>(
    Then<$Out2, $R2> t,
  );
}

class _ExitContributionCopyWithImpl<$R, $Out>
    extends ClassCopyWithBase<$R, ExitContribution, $Out>
    implements ExitContributionCopyWith<$R, ExitContribution, $Out> {
  _ExitContributionCopyWithImpl(super.value, super.then, super.then2);

  @override
  late final ClassMapperBase<ExitContribution> $mapper =
      ExitContributionMapper.ensureInitialized();
  @override
  ExitStatusCopyWith<$R, ExitStatus, ExitStatus> get status =>
      $value.status.copyWith.$chain((v) => call(status: v));
  @override
  $R call({ExitStatus? status}) =>
      $apply(FieldCopyWithData({if (status != null) #status: status}));
  @override
  ExitContribution $make(CopyWithData data) =>
      ExitContribution(status: data.get(#status, or: $value.status));

  @override
  ExitContributionCopyWith<$R2, ExitContribution, $Out2> $chain<$R2, $Out2>(
    Then<$Out2, $R2> t,
  ) => _ExitContributionCopyWithImpl<$R2, $Out2>($value, $cast, t);
}

