// coverage:ignore-file
// GENERATED CODE - DO NOT MODIFY BY HAND
// dart format off
// ignore_for_file: type=lint
// ignore_for_file: invalid_use_of_protected_member
// ignore_for_file: unused_element, unnecessary_cast, override_on_non_overriding_member
// ignore_for_file: strict_raw_type, inference_failure_on_untyped_parameter

part of 'job_running_in_background.dart';

class JobRunningInBackgroundMapper
    extends ClassMapperBase<JobRunningInBackground> {
  JobRunningInBackgroundMapper._();

  static JobRunningInBackgroundMapper? _instance;
  static JobRunningInBackgroundMapper ensureInitialized() {
    if (_instance == null) {
      MapperContainer.globals.use(_instance = JobRunningInBackgroundMapper._());
      ToolCallIdentityMapper.ensureInitialized();
    }
    return _instance!;
  }

  @override
  final String id = 'JobRunningInBackground';

  static ToolCallIdentity _$identity(JobRunningInBackground v) => v.identity;
  static const Field<JobRunningInBackground, ToolCallIdentity> _f$identity =
      Field('identity', _$identity);
  static String _$toolName(JobRunningInBackground v) => v.toolName;
  static const Field<JobRunningInBackground, String> _f$toolName = Field(
    'toolName',
    _$toolName,
  );
  static String _$labelTemplate(JobRunningInBackground v) => v.labelTemplate;
  static const Field<JobRunningInBackground, String> _f$labelTemplate = Field(
    'labelTemplate',
    _$labelTemplate,
    opt: true,
    def: '',
  );
  static Map<String, Object?> _$labelArguments(JobRunningInBackground v) =>
      v.labelArguments;
  static const Field<JobRunningInBackground, Map<String, Object?>>
  _f$labelArguments = Field(
    'labelArguments',
    _$labelArguments,
    opt: true,
    def: const {},
  );

  @override
  final MappableFields<JobRunningInBackground> fields = const {
    #identity: _f$identity,
    #toolName: _f$toolName,
    #labelTemplate: _f$labelTemplate,
    #labelArguments: _f$labelArguments,
  };

  static JobRunningInBackground _instantiate(DecodingData data) {
    return JobRunningInBackground(
      identity: data.dec(_f$identity),
      toolName: data.dec(_f$toolName),
      labelTemplate: data.dec(_f$labelTemplate),
      labelArguments: data.dec(_f$labelArguments),
    );
  }

  @override
  final Function instantiate = _instantiate;

  static JobRunningInBackground fromMap(Map<String, dynamic> map) {
    return ensureInitialized().decodeMap<JobRunningInBackground>(map);
  }

  static JobRunningInBackground fromJson(String json) {
    return ensureInitialized().decodeJson<JobRunningInBackground>(json);
  }
}

mixin JobRunningInBackgroundMappable {
  String toJson() {
    return JobRunningInBackgroundMapper.ensureInitialized()
        .encodeJson<JobRunningInBackground>(this as JobRunningInBackground);
  }

  Map<String, dynamic> toMap() {
    return JobRunningInBackgroundMapper.ensureInitialized()
        .encodeMap<JobRunningInBackground>(this as JobRunningInBackground);
  }

  JobRunningInBackgroundCopyWith<
    JobRunningInBackground,
    JobRunningInBackground,
    JobRunningInBackground
  >
  get copyWith =>
      _JobRunningInBackgroundCopyWithImpl<
        JobRunningInBackground,
        JobRunningInBackground
      >(this as JobRunningInBackground, $identity, $identity);
  @override
  String toString() {
    return JobRunningInBackgroundMapper.ensureInitialized().stringifyValue(
      this as JobRunningInBackground,
    );
  }

  @override
  bool operator ==(Object other) {
    return JobRunningInBackgroundMapper.ensureInitialized().equalsValue(
      this as JobRunningInBackground,
      other,
    );
  }

  @override
  int get hashCode {
    return JobRunningInBackgroundMapper.ensureInitialized().hashValue(
      this as JobRunningInBackground,
    );
  }
}

extension JobRunningInBackgroundValueCopy<$R, $Out>
    on ObjectCopyWith<$R, JobRunningInBackground, $Out> {
  JobRunningInBackgroundCopyWith<$R, JobRunningInBackground, $Out>
  get $asJobRunningInBackground => $base.as(
    (v, t, t2) => _JobRunningInBackgroundCopyWithImpl<$R, $Out>(v, t, t2),
  );
}

abstract class JobRunningInBackgroundCopyWith<
  $R,
  $In extends JobRunningInBackground,
  $Out
>
    implements ClassCopyWith<$R, $In, $Out> {
  ToolCallIdentityCopyWith<$R, ToolCallIdentity, ToolCallIdentity> get identity;
  MapCopyWith<$R, String, Object?, ObjectCopyWith<$R, Object?, Object?>?>
  get labelArguments;
  $R call({
    ToolCallIdentity? identity,
    String? toolName,
    String? labelTemplate,
    Map<String, Object?>? labelArguments,
  });
  JobRunningInBackgroundCopyWith<$R2, $In, $Out2> $chain<$R2, $Out2>(
    Then<$Out2, $R2> t,
  );
}

class _JobRunningInBackgroundCopyWithImpl<$R, $Out>
    extends ClassCopyWithBase<$R, JobRunningInBackground, $Out>
    implements
        JobRunningInBackgroundCopyWith<$R, JobRunningInBackground, $Out> {
  _JobRunningInBackgroundCopyWithImpl(super.value, super.then, super.then2);

  @override
  late final ClassMapperBase<JobRunningInBackground> $mapper =
      JobRunningInBackgroundMapper.ensureInitialized();
  @override
  ToolCallIdentityCopyWith<$R, ToolCallIdentity, ToolCallIdentity>
  get identity => $value.identity.copyWith.$chain((v) => call(identity: v));
  @override
  MapCopyWith<$R, String, Object?, ObjectCopyWith<$R, Object?, Object?>?>
  get labelArguments => MapCopyWith(
    $value.labelArguments,
    (v, t) => ObjectCopyWith(v, $identity, t),
    (v) => call(labelArguments: v),
  );
  @override
  $R call({
    ToolCallIdentity? identity,
    String? toolName,
    String? labelTemplate,
    Map<String, Object?>? labelArguments,
  }) => $apply(
    FieldCopyWithData({
      if (identity != null) #identity: identity,
      if (toolName != null) #toolName: toolName,
      if (labelTemplate != null) #labelTemplate: labelTemplate,
      if (labelArguments != null) #labelArguments: labelArguments,
    }),
  );
  @override
  JobRunningInBackground $make(CopyWithData data) => JobRunningInBackground(
    identity: data.get(#identity, or: $value.identity),
    toolName: data.get(#toolName, or: $value.toolName),
    labelTemplate: data.get(#labelTemplate, or: $value.labelTemplate),
    labelArguments: data.get(#labelArguments, or: $value.labelArguments),
  );

  @override
  JobRunningInBackgroundCopyWith<$R2, JobRunningInBackground, $Out2>
  $chain<$R2, $Out2>(Then<$Out2, $R2> t) =>
      _JobRunningInBackgroundCopyWithImpl<$R2, $Out2>($value, $cast, t);
}

