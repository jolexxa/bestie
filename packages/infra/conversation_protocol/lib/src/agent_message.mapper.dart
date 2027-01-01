// coverage:ignore-file
// GENERATED CODE - DO NOT MODIFY BY HAND
// dart format off
// ignore_for_file: type=lint
// ignore_for_file: invalid_use_of_protected_member
// ignore_for_file: unused_element, unnecessary_cast, override_on_non_overriding_member
// ignore_for_file: strict_raw_type, inference_failure_on_untyped_parameter

part of 'agent_message.dart';

class AgentMessageMapper extends ClassMapperBase<AgentMessage> {
  AgentMessageMapper._();

  static AgentMessageMapper? _instance;
  static AgentMessageMapper ensureInitialized() {
    if (_instance == null) {
      MapperContainer.globals.use(_instance = AgentMessageMapper._());
      MessageBodyMapper.ensureInitialized();
    }
    return _instance!;
  }

  @override
  final String id = 'AgentMessage';

  static String _$from(AgentMessage v) => v.from;
  static const Field<AgentMessage, String> _f$from = Field('from', _$from);
  static AgentName _$name(AgentMessage v) => v.name;
  static const Field<AgentMessage, AgentName> _f$name = Field('name', _$name);
  static MessageBody _$body(AgentMessage v) => v.body;
  static const Field<AgentMessage, MessageBody> _f$body = Field('body', _$body);
  static String? _$assignmentId(AgentMessage v) => v.assignmentId;
  static const Field<AgentMessage, String> _f$assignmentId = Field(
    'assignmentId',
    _$assignmentId,
    opt: true,
  );

  @override
  final MappableFields<AgentMessage> fields = const {
    #from: _f$from,
    #name: _f$name,
    #body: _f$body,
    #assignmentId: _f$assignmentId,
  };

  static AgentMessage _instantiate(DecodingData data) {
    return AgentMessage(
      from: data.dec(_f$from),
      name: data.dec(_f$name),
      body: data.dec(_f$body),
      assignmentId: data.dec(_f$assignmentId),
    );
  }

  @override
  final Function instantiate = _instantiate;

  static AgentMessage fromMap(Map<String, dynamic> map) {
    return ensureInitialized().decodeMap<AgentMessage>(map);
  }

  static AgentMessage fromJson(String json) {
    return ensureInitialized().decodeJson<AgentMessage>(json);
  }
}

mixin AgentMessageMappable {
  String toJson() {
    return AgentMessageMapper.ensureInitialized().encodeJson<AgentMessage>(
      this as AgentMessage,
    );
  }

  Map<String, dynamic> toMap() {
    return AgentMessageMapper.ensureInitialized().encodeMap<AgentMessage>(
      this as AgentMessage,
    );
  }

  AgentMessageCopyWith<AgentMessage, AgentMessage, AgentMessage> get copyWith =>
      _AgentMessageCopyWithImpl<AgentMessage, AgentMessage>(
        this as AgentMessage,
        $identity,
        $identity,
      );
  @override
  String toString() {
    return AgentMessageMapper.ensureInitialized().stringifyValue(
      this as AgentMessage,
    );
  }

  @override
  bool operator ==(Object other) {
    return AgentMessageMapper.ensureInitialized().equalsValue(
      this as AgentMessage,
      other,
    );
  }

  @override
  int get hashCode {
    return AgentMessageMapper.ensureInitialized().hashValue(
      this as AgentMessage,
    );
  }
}

extension AgentMessageValueCopy<$R, $Out>
    on ObjectCopyWith<$R, AgentMessage, $Out> {
  AgentMessageCopyWith<$R, AgentMessage, $Out> get $asAgentMessage =>
      $base.as((v, t, t2) => _AgentMessageCopyWithImpl<$R, $Out>(v, t, t2));
}

abstract class AgentMessageCopyWith<$R, $In extends AgentMessage, $Out>
    implements ClassCopyWith<$R, $In, $Out> {
  MessageBodyCopyWith<$R, MessageBody, MessageBody> get body;
  $R call({
    String? from,
    AgentName? name,
    MessageBody? body,
    String? assignmentId,
  });
  AgentMessageCopyWith<$R2, $In, $Out2> $chain<$R2, $Out2>(Then<$Out2, $R2> t);
}

class _AgentMessageCopyWithImpl<$R, $Out>
    extends ClassCopyWithBase<$R, AgentMessage, $Out>
    implements AgentMessageCopyWith<$R, AgentMessage, $Out> {
  _AgentMessageCopyWithImpl(super.value, super.then, super.then2);

  @override
  late final ClassMapperBase<AgentMessage> $mapper =
      AgentMessageMapper.ensureInitialized();
  @override
  MessageBodyCopyWith<$R, MessageBody, MessageBody> get body =>
      $value.body.copyWith.$chain((v) => call(body: v));
  @override
  $R call({
    String? from,
    AgentName? name,
    MessageBody? body,
    Object? assignmentId = $none,
  }) => $apply(
    FieldCopyWithData({
      if (from != null) #from: from,
      if (name != null) #name: name,
      if (body != null) #body: body,
      if (assignmentId != $none) #assignmentId: assignmentId,
    }),
  );
  @override
  AgentMessage $make(CopyWithData data) => AgentMessage(
    from: data.get(#from, or: $value.from),
    name: data.get(#name, or: $value.name),
    body: data.get(#body, or: $value.body),
    assignmentId: data.get(#assignmentId, or: $value.assignmentId),
  );

  @override
  AgentMessageCopyWith<$R2, AgentMessage, $Out2> $chain<$R2, $Out2>(
    Then<$Out2, $R2> t,
  ) => _AgentMessageCopyWithImpl<$R2, $Out2>($value, $cast, t);
}

class MessageBodyMapper extends ClassMapperBase<MessageBody> {
  MessageBodyMapper._();

  static MessageBodyMapper? _instance;
  static MessageBodyMapper ensureInitialized() {
    if (_instance == null) {
      MapperContainer.globals.use(_instance = MessageBodyMapper._());
      TextBodyMapper.ensureInitialized();
      SettledBodyMapper.ensureInitialized();
    }
    return _instance!;
  }

  @override
  final String id = 'MessageBody';

  @override
  final MappableFields<MessageBody> fields = const {};

  static MessageBody _instantiate(DecodingData data) {
    throw MapperException.missingSubclass(
      'MessageBody',
      'type',
      '${data.value['type']}',
    );
  }

  @override
  final Function instantiate = _instantiate;

  static MessageBody fromMap(Map<String, dynamic> map) {
    return ensureInitialized().decodeMap<MessageBody>(map);
  }

  static MessageBody fromJson(String json) {
    return ensureInitialized().decodeJson<MessageBody>(json);
  }
}

mixin MessageBodyMappable {
  String toJson();
  Map<String, dynamic> toMap();
  MessageBodyCopyWith<MessageBody, MessageBody, MessageBody> get copyWith;
}

abstract class MessageBodyCopyWith<$R, $In extends MessageBody, $Out>
    implements ClassCopyWith<$R, $In, $Out> {
  $R call();
  MessageBodyCopyWith<$R2, $In, $Out2> $chain<$R2, $Out2>(Then<$Out2, $R2> t);
}

class TextBodyMapper extends SubClassMapperBase<TextBody> {
  TextBodyMapper._();

  static TextBodyMapper? _instance;
  static TextBodyMapper ensureInitialized() {
    if (_instance == null) {
      MapperContainer.globals.use(_instance = TextBodyMapper._());
      MessageBodyMapper.ensureInitialized().addSubMapper(_instance!);
    }
    return _instance!;
  }

  @override
  final String id = 'TextBody';

  static String _$text(TextBody v) => v.text;
  static const Field<TextBody, String> _f$text = Field('text', _$text);

  @override
  final MappableFields<TextBody> fields = const {#text: _f$text};

  @override
  final String discriminatorKey = 'type';
  @override
  final dynamic discriminatorValue = 'text';
  @override
  late final ClassMapperBase superMapper =
      MessageBodyMapper.ensureInitialized();

  static TextBody _instantiate(DecodingData data) {
    return TextBody(data.dec(_f$text));
  }

  @override
  final Function instantiate = _instantiate;

  static TextBody fromMap(Map<String, dynamic> map) {
    return ensureInitialized().decodeMap<TextBody>(map);
  }

  static TextBody fromJson(String json) {
    return ensureInitialized().decodeJson<TextBody>(json);
  }
}

mixin TextBodyMappable {
  String toJson() {
    return TextBodyMapper.ensureInitialized().encodeJson<TextBody>(
      this as TextBody,
    );
  }

  Map<String, dynamic> toMap() {
    return TextBodyMapper.ensureInitialized().encodeMap<TextBody>(
      this as TextBody,
    );
  }

  TextBodyCopyWith<TextBody, TextBody, TextBody> get copyWith =>
      _TextBodyCopyWithImpl<TextBody, TextBody>(
        this as TextBody,
        $identity,
        $identity,
      );
  @override
  String toString() {
    return TextBodyMapper.ensureInitialized().stringifyValue(this as TextBody);
  }

  @override
  bool operator ==(Object other) {
    return TextBodyMapper.ensureInitialized().equalsValue(
      this as TextBody,
      other,
    );
  }

  @override
  int get hashCode {
    return TextBodyMapper.ensureInitialized().hashValue(this as TextBody);
  }
}

extension TextBodyValueCopy<$R, $Out> on ObjectCopyWith<$R, TextBody, $Out> {
  TextBodyCopyWith<$R, TextBody, $Out> get $asTextBody =>
      $base.as((v, t, t2) => _TextBodyCopyWithImpl<$R, $Out>(v, t, t2));
}

abstract class TextBodyCopyWith<$R, $In extends TextBody, $Out>
    implements MessageBodyCopyWith<$R, $In, $Out> {
  @override
  $R call({String? text});
  TextBodyCopyWith<$R2, $In, $Out2> $chain<$R2, $Out2>(Then<$Out2, $R2> t);
}

class _TextBodyCopyWithImpl<$R, $Out>
    extends ClassCopyWithBase<$R, TextBody, $Out>
    implements TextBodyCopyWith<$R, TextBody, $Out> {
  _TextBodyCopyWithImpl(super.value, super.then, super.then2);

  @override
  late final ClassMapperBase<TextBody> $mapper =
      TextBodyMapper.ensureInitialized();
  @override
  $R call({String? text}) =>
      $apply(FieldCopyWithData({if (text != null) #text: text}));
  @override
  TextBody $make(CopyWithData data) =>
      TextBody(data.get(#text, or: $value.text));

  @override
  TextBodyCopyWith<$R2, TextBody, $Out2> $chain<$R2, $Out2>(
    Then<$Out2, $R2> t,
  ) => _TextBodyCopyWithImpl<$R2, $Out2>($value, $cast, t);
}

class SettledBodyMapper extends SubClassMapperBase<SettledBody> {
  SettledBodyMapper._();

  static SettledBodyMapper? _instance;
  static SettledBodyMapper ensureInitialized() {
    if (_instance == null) {
      MapperContainer.globals.use(_instance = SettledBodyMapper._());
      MessageBodyMapper.ensureInitialized().addSubMapper(_instance!);
      RunOutcomeMapper.ensureInitialized();
    }
    return _instance!;
  }

  @override
  final String id = 'SettledBody';

  static RunOutcome _$outcome(SettledBody v) => v.outcome;
  static const Field<SettledBody, RunOutcome> _f$outcome = Field(
    'outcome',
    _$outcome,
  );

  @override
  final MappableFields<SettledBody> fields = const {#outcome: _f$outcome};

  @override
  final String discriminatorKey = 'type';
  @override
  final dynamic discriminatorValue = 'settled';
  @override
  late final ClassMapperBase superMapper =
      MessageBodyMapper.ensureInitialized();

  static SettledBody _instantiate(DecodingData data) {
    return SettledBody(data.dec(_f$outcome));
  }

  @override
  final Function instantiate = _instantiate;

  static SettledBody fromMap(Map<String, dynamic> map) {
    return ensureInitialized().decodeMap<SettledBody>(map);
  }

  static SettledBody fromJson(String json) {
    return ensureInitialized().decodeJson<SettledBody>(json);
  }
}

mixin SettledBodyMappable {
  String toJson() {
    return SettledBodyMapper.ensureInitialized().encodeJson<SettledBody>(
      this as SettledBody,
    );
  }

  Map<String, dynamic> toMap() {
    return SettledBodyMapper.ensureInitialized().encodeMap<SettledBody>(
      this as SettledBody,
    );
  }

  SettledBodyCopyWith<SettledBody, SettledBody, SettledBody> get copyWith =>
      _SettledBodyCopyWithImpl<SettledBody, SettledBody>(
        this as SettledBody,
        $identity,
        $identity,
      );
  @override
  String toString() {
    return SettledBodyMapper.ensureInitialized().stringifyValue(
      this as SettledBody,
    );
  }

  @override
  bool operator ==(Object other) {
    return SettledBodyMapper.ensureInitialized().equalsValue(
      this as SettledBody,
      other,
    );
  }

  @override
  int get hashCode {
    return SettledBodyMapper.ensureInitialized().hashValue(this as SettledBody);
  }
}

extension SettledBodyValueCopy<$R, $Out>
    on ObjectCopyWith<$R, SettledBody, $Out> {
  SettledBodyCopyWith<$R, SettledBody, $Out> get $asSettledBody =>
      $base.as((v, t, t2) => _SettledBodyCopyWithImpl<$R, $Out>(v, t, t2));
}

abstract class SettledBodyCopyWith<$R, $In extends SettledBody, $Out>
    implements MessageBodyCopyWith<$R, $In, $Out> {
  RunOutcomeCopyWith<$R, RunOutcome, RunOutcome> get outcome;
  @override
  $R call({RunOutcome? outcome});
  SettledBodyCopyWith<$R2, $In, $Out2> $chain<$R2, $Out2>(Then<$Out2, $R2> t);
}

class _SettledBodyCopyWithImpl<$R, $Out>
    extends ClassCopyWithBase<$R, SettledBody, $Out>
    implements SettledBodyCopyWith<$R, SettledBody, $Out> {
  _SettledBodyCopyWithImpl(super.value, super.then, super.then2);

  @override
  late final ClassMapperBase<SettledBody> $mapper =
      SettledBodyMapper.ensureInitialized();
  @override
  RunOutcomeCopyWith<$R, RunOutcome, RunOutcome> get outcome =>
      $value.outcome.copyWith.$chain((v) => call(outcome: v));
  @override
  $R call({RunOutcome? outcome}) =>
      $apply(FieldCopyWithData({if (outcome != null) #outcome: outcome}));
  @override
  SettledBody $make(CopyWithData data) =>
      SettledBody(data.get(#outcome, or: $value.outcome));

  @override
  SettledBodyCopyWith<$R2, SettledBody, $Out2> $chain<$R2, $Out2>(
    Then<$Out2, $R2> t,
  ) => _SettledBodyCopyWithImpl<$R2, $Out2>($value, $cast, t);
}

class RunOutcomeMapper extends ClassMapperBase<RunOutcome> {
  RunOutcomeMapper._();

  static RunOutcomeMapper? _instance;
  static RunOutcomeMapper ensureInitialized() {
    if (_instance == null) {
      MapperContainer.globals.use(_instance = RunOutcomeMapper._());
      RunFinishedMapper.ensureInitialized();
      RunFailedMapper.ensureInitialized();
      RunStoppedMapper.ensureInitialized();
    }
    return _instance!;
  }

  @override
  final String id = 'RunOutcome';

  @override
  final MappableFields<RunOutcome> fields = const {};

  static RunOutcome _instantiate(DecodingData data) {
    throw MapperException.missingSubclass(
      'RunOutcome',
      'type',
      '${data.value['type']}',
    );
  }

  @override
  final Function instantiate = _instantiate;

  static RunOutcome fromMap(Map<String, dynamic> map) {
    return ensureInitialized().decodeMap<RunOutcome>(map);
  }

  static RunOutcome fromJson(String json) {
    return ensureInitialized().decodeJson<RunOutcome>(json);
  }
}

mixin RunOutcomeMappable {
  String toJson();
  Map<String, dynamic> toMap();
  RunOutcomeCopyWith<RunOutcome, RunOutcome, RunOutcome> get copyWith;
}

abstract class RunOutcomeCopyWith<$R, $In extends RunOutcome, $Out>
    implements ClassCopyWith<$R, $In, $Out> {
  $R call();
  RunOutcomeCopyWith<$R2, $In, $Out2> $chain<$R2, $Out2>(Then<$Out2, $R2> t);
}

class RunFinishedMapper extends SubClassMapperBase<RunFinished> {
  RunFinishedMapper._();

  static RunFinishedMapper? _instance;
  static RunFinishedMapper ensureInitialized() {
    if (_instance == null) {
      MapperContainer.globals.use(_instance = RunFinishedMapper._());
      RunOutcomeMapper.ensureInitialized().addSubMapper(_instance!);
    }
    return _instance!;
  }

  @override
  final String id = 'RunFinished';

  static int _$tokens(RunFinished v) => v.tokens;
  static const Field<RunFinished, int> _f$tokens = Field('tokens', _$tokens);

  @override
  final MappableFields<RunFinished> fields = const {#tokens: _f$tokens};

  @override
  final String discriminatorKey = 'type';
  @override
  final dynamic discriminatorValue = 'finished';
  @override
  late final ClassMapperBase superMapper = RunOutcomeMapper.ensureInitialized();

  static RunFinished _instantiate(DecodingData data) {
    return RunFinished(tokens: data.dec(_f$tokens));
  }

  @override
  final Function instantiate = _instantiate;

  static RunFinished fromMap(Map<String, dynamic> map) {
    return ensureInitialized().decodeMap<RunFinished>(map);
  }

  static RunFinished fromJson(String json) {
    return ensureInitialized().decodeJson<RunFinished>(json);
  }
}

mixin RunFinishedMappable {
  String toJson() {
    return RunFinishedMapper.ensureInitialized().encodeJson<RunFinished>(
      this as RunFinished,
    );
  }

  Map<String, dynamic> toMap() {
    return RunFinishedMapper.ensureInitialized().encodeMap<RunFinished>(
      this as RunFinished,
    );
  }

  RunFinishedCopyWith<RunFinished, RunFinished, RunFinished> get copyWith =>
      _RunFinishedCopyWithImpl<RunFinished, RunFinished>(
        this as RunFinished,
        $identity,
        $identity,
      );
  @override
  String toString() {
    return RunFinishedMapper.ensureInitialized().stringifyValue(
      this as RunFinished,
    );
  }

  @override
  bool operator ==(Object other) {
    return RunFinishedMapper.ensureInitialized().equalsValue(
      this as RunFinished,
      other,
    );
  }

  @override
  int get hashCode {
    return RunFinishedMapper.ensureInitialized().hashValue(this as RunFinished);
  }
}

extension RunFinishedValueCopy<$R, $Out>
    on ObjectCopyWith<$R, RunFinished, $Out> {
  RunFinishedCopyWith<$R, RunFinished, $Out> get $asRunFinished =>
      $base.as((v, t, t2) => _RunFinishedCopyWithImpl<$R, $Out>(v, t, t2));
}

abstract class RunFinishedCopyWith<$R, $In extends RunFinished, $Out>
    implements RunOutcomeCopyWith<$R, $In, $Out> {
  @override
  $R call({int? tokens});
  RunFinishedCopyWith<$R2, $In, $Out2> $chain<$R2, $Out2>(Then<$Out2, $R2> t);
}

class _RunFinishedCopyWithImpl<$R, $Out>
    extends ClassCopyWithBase<$R, RunFinished, $Out>
    implements RunFinishedCopyWith<$R, RunFinished, $Out> {
  _RunFinishedCopyWithImpl(super.value, super.then, super.then2);

  @override
  late final ClassMapperBase<RunFinished> $mapper =
      RunFinishedMapper.ensureInitialized();
  @override
  $R call({int? tokens}) =>
      $apply(FieldCopyWithData({if (tokens != null) #tokens: tokens}));
  @override
  RunFinished $make(CopyWithData data) =>
      RunFinished(tokens: data.get(#tokens, or: $value.tokens));

  @override
  RunFinishedCopyWith<$R2, RunFinished, $Out2> $chain<$R2, $Out2>(
    Then<$Out2, $R2> t,
  ) => _RunFinishedCopyWithImpl<$R2, $Out2>($value, $cast, t);
}

class RunFailedMapper extends SubClassMapperBase<RunFailed> {
  RunFailedMapper._();

  static RunFailedMapper? _instance;
  static RunFailedMapper ensureInitialized() {
    if (_instance == null) {
      MapperContainer.globals.use(_instance = RunFailedMapper._());
      RunOutcomeMapper.ensureInitialized().addSubMapper(_instance!);
    }
    return _instance!;
  }

  @override
  final String id = 'RunFailed';

  static String _$summary(RunFailed v) => v.summary;
  static const Field<RunFailed, String> _f$summary = Field(
    'summary',
    _$summary,
  );

  @override
  final MappableFields<RunFailed> fields = const {#summary: _f$summary};

  @override
  final String discriminatorKey = 'type';
  @override
  final dynamic discriminatorValue = 'failed';
  @override
  late final ClassMapperBase superMapper = RunOutcomeMapper.ensureInitialized();

  static RunFailed _instantiate(DecodingData data) {
    return RunFailed(summary: data.dec(_f$summary));
  }

  @override
  final Function instantiate = _instantiate;

  static RunFailed fromMap(Map<String, dynamic> map) {
    return ensureInitialized().decodeMap<RunFailed>(map);
  }

  static RunFailed fromJson(String json) {
    return ensureInitialized().decodeJson<RunFailed>(json);
  }
}

mixin RunFailedMappable {
  String toJson() {
    return RunFailedMapper.ensureInitialized().encodeJson<RunFailed>(
      this as RunFailed,
    );
  }

  Map<String, dynamic> toMap() {
    return RunFailedMapper.ensureInitialized().encodeMap<RunFailed>(
      this as RunFailed,
    );
  }

  RunFailedCopyWith<RunFailed, RunFailed, RunFailed> get copyWith =>
      _RunFailedCopyWithImpl<RunFailed, RunFailed>(
        this as RunFailed,
        $identity,
        $identity,
      );
  @override
  String toString() {
    return RunFailedMapper.ensureInitialized().stringifyValue(
      this as RunFailed,
    );
  }

  @override
  bool operator ==(Object other) {
    return RunFailedMapper.ensureInitialized().equalsValue(
      this as RunFailed,
      other,
    );
  }

  @override
  int get hashCode {
    return RunFailedMapper.ensureInitialized().hashValue(this as RunFailed);
  }
}

extension RunFailedValueCopy<$R, $Out> on ObjectCopyWith<$R, RunFailed, $Out> {
  RunFailedCopyWith<$R, RunFailed, $Out> get $asRunFailed =>
      $base.as((v, t, t2) => _RunFailedCopyWithImpl<$R, $Out>(v, t, t2));
}

abstract class RunFailedCopyWith<$R, $In extends RunFailed, $Out>
    implements RunOutcomeCopyWith<$R, $In, $Out> {
  @override
  $R call({String? summary});
  RunFailedCopyWith<$R2, $In, $Out2> $chain<$R2, $Out2>(Then<$Out2, $R2> t);
}

class _RunFailedCopyWithImpl<$R, $Out>
    extends ClassCopyWithBase<$R, RunFailed, $Out>
    implements RunFailedCopyWith<$R, RunFailed, $Out> {
  _RunFailedCopyWithImpl(super.value, super.then, super.then2);

  @override
  late final ClassMapperBase<RunFailed> $mapper =
      RunFailedMapper.ensureInitialized();
  @override
  $R call({String? summary}) =>
      $apply(FieldCopyWithData({if (summary != null) #summary: summary}));
  @override
  RunFailed $make(CopyWithData data) =>
      RunFailed(summary: data.get(#summary, or: $value.summary));

  @override
  RunFailedCopyWith<$R2, RunFailed, $Out2> $chain<$R2, $Out2>(
    Then<$Out2, $R2> t,
  ) => _RunFailedCopyWithImpl<$R2, $Out2>($value, $cast, t);
}

class RunStoppedMapper extends SubClassMapperBase<RunStopped> {
  RunStoppedMapper._();

  static RunStoppedMapper? _instance;
  static RunStoppedMapper ensureInitialized() {
    if (_instance == null) {
      MapperContainer.globals.use(_instance = RunStoppedMapper._());
      RunOutcomeMapper.ensureInitialized().addSubMapper(_instance!);
    }
    return _instance!;
  }

  @override
  final String id = 'RunStopped';

  @override
  final MappableFields<RunStopped> fields = const {};

  @override
  final String discriminatorKey = 'type';
  @override
  final dynamic discriminatorValue = 'stopped';
  @override
  late final ClassMapperBase superMapper = RunOutcomeMapper.ensureInitialized();

  static RunStopped _instantiate(DecodingData data) {
    return RunStopped();
  }

  @override
  final Function instantiate = _instantiate;

  static RunStopped fromMap(Map<String, dynamic> map) {
    return ensureInitialized().decodeMap<RunStopped>(map);
  }

  static RunStopped fromJson(String json) {
    return ensureInitialized().decodeJson<RunStopped>(json);
  }
}

mixin RunStoppedMappable {
  String toJson() {
    return RunStoppedMapper.ensureInitialized().encodeJson<RunStopped>(
      this as RunStopped,
    );
  }

  Map<String, dynamic> toMap() {
    return RunStoppedMapper.ensureInitialized().encodeMap<RunStopped>(
      this as RunStopped,
    );
  }

  RunStoppedCopyWith<RunStopped, RunStopped, RunStopped> get copyWith =>
      _RunStoppedCopyWithImpl<RunStopped, RunStopped>(
        this as RunStopped,
        $identity,
        $identity,
      );
  @override
  String toString() {
    return RunStoppedMapper.ensureInitialized().stringifyValue(
      this as RunStopped,
    );
  }

  @override
  bool operator ==(Object other) {
    return RunStoppedMapper.ensureInitialized().equalsValue(
      this as RunStopped,
      other,
    );
  }

  @override
  int get hashCode {
    return RunStoppedMapper.ensureInitialized().hashValue(this as RunStopped);
  }
}

extension RunStoppedValueCopy<$R, $Out>
    on ObjectCopyWith<$R, RunStopped, $Out> {
  RunStoppedCopyWith<$R, RunStopped, $Out> get $asRunStopped =>
      $base.as((v, t, t2) => _RunStoppedCopyWithImpl<$R, $Out>(v, t, t2));
}

abstract class RunStoppedCopyWith<$R, $In extends RunStopped, $Out>
    implements RunOutcomeCopyWith<$R, $In, $Out> {
  @override
  $R call();
  RunStoppedCopyWith<$R2, $In, $Out2> $chain<$R2, $Out2>(Then<$Out2, $R2> t);
}

class _RunStoppedCopyWithImpl<$R, $Out>
    extends ClassCopyWithBase<$R, RunStopped, $Out>
    implements RunStoppedCopyWith<$R, RunStopped, $Out> {
  _RunStoppedCopyWithImpl(super.value, super.then, super.then2);

  @override
  late final ClassMapperBase<RunStopped> $mapper =
      RunStoppedMapper.ensureInitialized();
  @override
  $R call() => $apply(FieldCopyWithData({}));
  @override
  RunStopped $make(CopyWithData data) => RunStopped();

  @override
  RunStoppedCopyWith<$R2, RunStopped, $Out2> $chain<$R2, $Out2>(
    Then<$Out2, $R2> t,
  ) => _RunStoppedCopyWithImpl<$R2, $Out2>($value, $cast, t);
}

