// coverage:ignore-file
// GENERATED CODE - DO NOT MODIFY BY HAND
// dart format off
// ignore_for_file: type=lint
// ignore_for_file: invalid_use_of_protected_member
// ignore_for_file: unused_element, unnecessary_cast, override_on_non_overriding_member
// ignore_for_file: strict_raw_type, inference_failure_on_untyped_parameter

part of 'history_operation.dart';

class HistoryOutcomeMapper extends EnumMapper<HistoryOutcome> {
  HistoryOutcomeMapper._();

  static HistoryOutcomeMapper? _instance;
  static HistoryOutcomeMapper ensureInitialized() {
    if (_instance == null) {
      MapperContainer.globals.use(_instance = HistoryOutcomeMapper._());
    }
    return _instance!;
  }

  static HistoryOutcome fromValue(dynamic value) {
    ensureInitialized();
    return MapperContainer.globals.fromValue(value);
  }

  @override
  HistoryOutcome decode(dynamic value) {
    switch (value) {
      case r'completed':
        return HistoryOutcome.completed;
      case r'failed':
        return HistoryOutcome.failed;
      case r'stopped':
        return HistoryOutcome.stopped;
      case r'interrupted':
        return HistoryOutcome.interrupted;
      case r'stopping':
        return HistoryOutcome.stopping;
      default:
        throw MapperException.unknownEnumValue(value);
    }
  }

  @override
  dynamic encode(HistoryOutcome self) {
    switch (self) {
      case HistoryOutcome.completed:
        return r'completed';
      case HistoryOutcome.failed:
        return r'failed';
      case HistoryOutcome.stopped:
        return r'stopped';
      case HistoryOutcome.interrupted:
        return r'interrupted';
      case HistoryOutcome.stopping:
        return r'stopping';
    }
  }
}

extension HistoryOutcomeMapperExtension on HistoryOutcome {
  String toValue() {
    HistoryOutcomeMapper.ensureInitialized();
    return MapperContainer.globals.toValue<HistoryOutcome>(this) as String;
  }
}

class HistoryEntryMapper extends ClassMapperBase<HistoryEntry> {
  HistoryEntryMapper._();

  static HistoryEntryMapper? _instance;
  static HistoryEntryMapper ensureInitialized() {
    if (_instance == null) {
      MapperContainer.globals.use(_instance = HistoryEntryMapper._());
    }
    return _instance!;
  }

  @override
  final String id = 'HistoryEntry';

  static String _$id(HistoryEntry v) => v.id;
  static const Field<HistoryEntry, String> _f$id = Field('id', _$id);
  static String? _$parentId(HistoryEntry v) => v.parentId;
  static const Field<HistoryEntry, String> _f$parentId = Field(
    'parentId',
    _$parentId,
  );
  static String? _$callId(HistoryEntry v) => v.callId;
  static const Field<HistoryEntry, String> _f$callId = Field(
    'callId',
    _$callId,
    opt: true,
  );
  static String? _$evidenceId(HistoryEntry v) => v.evidenceId;
  static const Field<HistoryEntry, String> _f$evidenceId = Field(
    'evidenceId',
    _$evidenceId,
    opt: true,
  );

  @override
  final MappableFields<HistoryEntry> fields = const {
    #id: _f$id,
    #parentId: _f$parentId,
    #callId: _f$callId,
    #evidenceId: _f$evidenceId,
  };

  static HistoryEntry _instantiate(DecodingData data) {
    return HistoryEntry(
      id: data.dec(_f$id),
      parentId: data.dec(_f$parentId),
      callId: data.dec(_f$callId),
      evidenceId: data.dec(_f$evidenceId),
    );
  }

  @override
  final Function instantiate = _instantiate;

  static HistoryEntry fromMap(Map<String, dynamic> map) {
    return ensureInitialized().decodeMap<HistoryEntry>(map);
  }

  static HistoryEntry fromJson(String json) {
    return ensureInitialized().decodeJson<HistoryEntry>(json);
  }
}

mixin HistoryEntryMappable {
  String toJson() {
    return HistoryEntryMapper.ensureInitialized().encodeJson<HistoryEntry>(
      this as HistoryEntry,
    );
  }

  Map<String, dynamic> toMap() {
    return HistoryEntryMapper.ensureInitialized().encodeMap<HistoryEntry>(
      this as HistoryEntry,
    );
  }
}

class AdmissionMapper extends ClassMapperBase<Admission> {
  AdmissionMapper._();

  static AdmissionMapper? _instance;
  static AdmissionMapper ensureInitialized() {
    if (_instance == null) {
      MapperContainer.globals.use(_instance = AdmissionMapper._());
    }
    return _instance!;
  }

  @override
  final String id = 'Admission';

  static String _$preRevisionId(Admission v) => v.preRevisionId;
  static const Field<Admission, String> _f$preRevisionId = Field(
    'preRevisionId',
    _$preRevisionId,
  );
  static String? _$userEntryId(Admission v) => v.userEntryId;
  static const Field<Admission, String> _f$userEntryId = Field(
    'userEntryId',
    _$userEntryId,
    opt: true,
  );
  static Set<String> _$consumed(Admission v) => v.consumed;
  static const Field<Admission, Set<String>> _f$consumed = Field(
    'consumed',
    _$consumed,
    opt: true,
    def: const {},
  );

  @override
  final MappableFields<Admission> fields = const {
    #preRevisionId: _f$preRevisionId,
    #userEntryId: _f$userEntryId,
    #consumed: _f$consumed,
  };

  static Admission _instantiate(DecodingData data) {
    return Admission(
      preRevisionId: data.dec(_f$preRevisionId),
      userEntryId: data.dec(_f$userEntryId),
      consumed: data.dec(_f$consumed),
    );
  }

  @override
  final Function instantiate = _instantiate;

  static Admission fromMap(Map<String, dynamic> map) {
    return ensureInitialized().decodeMap<Admission>(map);
  }

  static Admission fromJson(String json) {
    return ensureInitialized().decodeJson<Admission>(json);
  }
}

mixin AdmissionMappable {
  String toJson() {
    return AdmissionMapper.ensureInitialized().encodeJson<Admission>(
      this as Admission,
    );
  }

  Map<String, dynamic> toMap() {
    return AdmissionMapper.ensureInitialized().encodeMap<Admission>(
      this as Admission,
    );
  }
}

class HistoryOperationMapper extends ClassMapperBase<HistoryOperation> {
  HistoryOperationMapper._();

  static HistoryOperationMapper? _instance;
  static HistoryOperationMapper ensureInitialized() {
    if (_instance == null) {
      MapperContainer.globals.use(_instance = HistoryOperationMapper._());
      PositionChangedMapper.ensureInitialized();
      CallEvidenceMapper.ensureInitialized();
      DeliveryMapper.ensureInitialized();
      AssignmentStopMapper.ensureInitialized();
      HistoryEffectMapper.ensureInitialized();
    }
    return _instance!;
  }

  @override
  final String id = 'HistoryOperation';

  static String _$id(HistoryOperation v) => v.id;
  static const Field<HistoryOperation, String> _f$id = Field('id', _$id);
  static String _$agentId(HistoryOperation v) => v.agentId;
  static const Field<HistoryOperation, String> _f$agentId = Field(
    'agentId',
    _$agentId,
  );
  static Set<String> _$dependencies(HistoryOperation v) => v.dependencies;
  static const Field<HistoryOperation, Set<String>> _f$dependencies = Field(
    'dependencies',
    _$dependencies,
    opt: true,
    def: const {},
  );

  @override
  final MappableFields<HistoryOperation> fields = const {
    #id: _f$id,
    #agentId: _f$agentId,
    #dependencies: _f$dependencies,
  };

  static HistoryOperation _instantiate(DecodingData data) {
    throw MapperException.missingSubclass(
      'HistoryOperation',
      'kind',
      '${data.value['kind']}',
    );
  }

  @override
  final Function instantiate = _instantiate;

  static HistoryOperation fromMap(Map<String, dynamic> map) {
    return ensureInitialized().decodeMap<HistoryOperation>(map);
  }

  static HistoryOperation fromJson(String json) {
    return ensureInitialized().decodeJson<HistoryOperation>(json);
  }
}

mixin HistoryOperationMappable {
  String toJson();
  Map<String, dynamic> toMap();
}

class PositionChangedMapper extends SubClassMapperBase<PositionChanged> {
  PositionChangedMapper._();

  static PositionChangedMapper? _instance;
  static PositionChangedMapper ensureInitialized() {
    if (_instance == null) {
      MapperContainer.globals.use(_instance = PositionChangedMapper._());
      HistoryOperationMapper.ensureInitialized().addSubMapper(_instance!);
      AdmissionMapper.ensureInitialized();
      HistoryOutcomeMapper.ensureInitialized();
      HistoryEntryMapper.ensureInitialized();
    }
    return _instance!;
  }

  @override
  final String id = 'PositionChanged';

  static String _$id(PositionChanged v) => v.id;
  static const Field<PositionChanged, String> _f$id = Field('id', _$id);
  static String _$agentId(PositionChanged v) => v.agentId;
  static const Field<PositionChanged, String> _f$agentId = Field(
    'agentId',
    _$agentId,
  );
  static String? _$previousId(PositionChanged v) => v.previousId;
  static const Field<PositionChanged, String> _f$previousId = Field(
    'previousId',
    _$previousId,
  );
  static Admission? _$admission(PositionChanged v) => v.admission;
  static const Field<PositionChanged, Admission> _f$admission = Field(
    'admission',
    _$admission,
    opt: true,
  );
  static String? _$assignmentId(PositionChanged v) => v.assignmentId;
  static const Field<PositionChanged, String> _f$assignmentId = Field(
    'assignmentId',
    _$assignmentId,
    opt: true,
  );
  static String? _$responseId(PositionChanged v) => v.responseId;
  static const Field<PositionChanged, String> _f$responseId = Field(
    'responseId',
    _$responseId,
    opt: true,
  );
  static HistoryOutcome? _$outcome(PositionChanged v) => v.outcome;
  static const Field<PositionChanged, HistoryOutcome> _f$outcome = Field(
    'outcome',
    _$outcome,
    opt: true,
  );
  static List<HistoryEntry> _$entries(PositionChanged v) => v.entries;
  static const Field<PositionChanged, List<HistoryEntry>> _f$entries = Field(
    'entries',
    _$entries,
    opt: true,
    def: const [],
  );
  static List<String> _$calls(PositionChanged v) => v.calls;
  static const Field<PositionChanged, List<String>> _f$calls = Field(
    'calls',
    _$calls,
    opt: true,
    def: const [],
  );
  static Set<String> _$dependencies(PositionChanged v) => v.dependencies;
  static const Field<PositionChanged, Set<String>> _f$dependencies = Field(
    'dependencies',
    _$dependencies,
    opt: true,
    def: const {},
  );

  @override
  final MappableFields<PositionChanged> fields = const {
    #id: _f$id,
    #agentId: _f$agentId,
    #previousId: _f$previousId,
    #admission: _f$admission,
    #assignmentId: _f$assignmentId,
    #responseId: _f$responseId,
    #outcome: _f$outcome,
    #entries: _f$entries,
    #calls: _f$calls,
    #dependencies: _f$dependencies,
  };

  @override
  final String discriminatorKey = 'kind';
  @override
  final dynamic discriminatorValue = 'position';
  @override
  late final ClassMapperBase superMapper =
      HistoryOperationMapper.ensureInitialized();

  static PositionChanged _instantiate(DecodingData data) {
    return PositionChanged(
      id: data.dec(_f$id),
      agentId: data.dec(_f$agentId),
      previousId: data.dec(_f$previousId),
      admission: data.dec(_f$admission),
      assignmentId: data.dec(_f$assignmentId),
      responseId: data.dec(_f$responseId),
      outcome: data.dec(_f$outcome),
      entries: data.dec(_f$entries),
      calls: data.dec(_f$calls),
      dependencies: data.dec(_f$dependencies),
    );
  }

  @override
  final Function instantiate = _instantiate;

  static PositionChanged fromMap(Map<String, dynamic> map) {
    return ensureInitialized().decodeMap<PositionChanged>(map);
  }

  static PositionChanged fromJson(String json) {
    return ensureInitialized().decodeJson<PositionChanged>(json);
  }
}

mixin PositionChangedMappable {
  String toJson() {
    return PositionChangedMapper.ensureInitialized()
        .encodeJson<PositionChanged>(this as PositionChanged);
  }

  Map<String, dynamic> toMap() {
    return PositionChangedMapper.ensureInitialized().encodeMap<PositionChanged>(
      this as PositionChanged,
    );
  }
}

class CallEvidenceMapper extends SubClassMapperBase<CallEvidence> {
  CallEvidenceMapper._();

  static CallEvidenceMapper? _instance;
  static CallEvidenceMapper ensureInitialized() {
    if (_instance == null) {
      MapperContainer.globals.use(_instance = CallEvidenceMapper._());
      HistoryOperationMapper.ensureInitialized().addSubMapper(_instance!);
      ToolCallResponseMapper.ensureInitialized();
    }
    return _instance!;
  }

  @override
  final String id = 'CallEvidence';

  static String _$id(CallEvidence v) => v.id;
  static const Field<CallEvidence, String> _f$id = Field('id', _$id);
  static String _$agentId(CallEvidence v) => v.agentId;
  static const Field<CallEvidence, String> _f$agentId = Field(
    'agentId',
    _$agentId,
  );
  static String _$stepId(CallEvidence v) => v.stepId;
  static const Field<CallEvidence, String> _f$stepId = Field(
    'stepId',
    _$stepId,
  );
  static ToolCallResponse _$response(CallEvidence v) => v.response;
  static const Field<CallEvidence, ToolCallResponse> _f$response = Field(
    'response',
    _$response,
  );
  static String? _$artifact(CallEvidence v) => v.artifact;
  static const Field<CallEvidence, String> _f$artifact = Field(
    'artifact',
    _$artifact,
    opt: true,
  );
  static int? _$readableBytes(CallEvidence v) => v.readableBytes;
  static const Field<CallEvidence, int> _f$readableBytes = Field(
    'readableBytes',
    _$readableBytes,
    opt: true,
  );
  static Set<String> _$dependencies(CallEvidence v) => v.dependencies;
  static const Field<CallEvidence, Set<String>> _f$dependencies = Field(
    'dependencies',
    _$dependencies,
    opt: true,
    def: const {},
  );

  @override
  final MappableFields<CallEvidence> fields = const {
    #id: _f$id,
    #agentId: _f$agentId,
    #stepId: _f$stepId,
    #response: _f$response,
    #artifact: _f$artifact,
    #readableBytes: _f$readableBytes,
    #dependencies: _f$dependencies,
  };

  @override
  final String discriminatorKey = 'kind';
  @override
  final dynamic discriminatorValue = 'evidence';
  @override
  late final ClassMapperBase superMapper =
      HistoryOperationMapper.ensureInitialized();

  static CallEvidence _instantiate(DecodingData data) {
    return CallEvidence(
      id: data.dec(_f$id),
      agentId: data.dec(_f$agentId),
      stepId: data.dec(_f$stepId),
      response: data.dec(_f$response),
      artifact: data.dec(_f$artifact),
      readableBytes: data.dec(_f$readableBytes),
      dependencies: data.dec(_f$dependencies),
    );
  }

  @override
  final Function instantiate = _instantiate;

  static CallEvidence fromMap(Map<String, dynamic> map) {
    return ensureInitialized().decodeMap<CallEvidence>(map);
  }

  static CallEvidence fromJson(String json) {
    return ensureInitialized().decodeJson<CallEvidence>(json);
  }
}

mixin CallEvidenceMappable {
  String toJson() {
    return CallEvidenceMapper.ensureInitialized().encodeJson<CallEvidence>(
      this as CallEvidence,
    );
  }

  Map<String, dynamic> toMap() {
    return CallEvidenceMapper.ensureInitialized().encodeMap<CallEvidence>(
      this as CallEvidence,
    );
  }
}

class DeliveryMapper extends SubClassMapperBase<Delivery> {
  DeliveryMapper._();

  static DeliveryMapper? _instance;
  static DeliveryMapper ensureInitialized() {
    if (_instance == null) {
      MapperContainer.globals.use(_instance = DeliveryMapper._());
      HistoryOperationMapper.ensureInitialized().addSubMapper(_instance!);
      MessageDeliveryMapper.ensureInitialized();
      ReportDeliveryMapper.ensureInitialized();
    }
    return _instance!;
  }

  @override
  final String id = 'Delivery';

  static String _$id(Delivery v) => v.id;
  static const Field<Delivery, String> _f$id = Field('id', _$id);
  static String _$agentId(Delivery v) => v.agentId;
  static const Field<Delivery, String> _f$agentId = Field('agentId', _$agentId);
  static String _$producerId(Delivery v) => v.producerId;
  static const Field<Delivery, String> _f$producerId = Field(
    'producerId',
    _$producerId,
  );
  static String _$recipientId(Delivery v) => v.recipientId;
  static const Field<Delivery, String> _f$recipientId = Field(
    'recipientId',
    _$recipientId,
  );
  static Set<String> _$dependencies(Delivery v) => v.dependencies;
  static const Field<Delivery, Set<String>> _f$dependencies = Field(
    'dependencies',
    _$dependencies,
    opt: true,
    def: const {},
  );

  @override
  final MappableFields<Delivery> fields = const {
    #id: _f$id,
    #agentId: _f$agentId,
    #producerId: _f$producerId,
    #recipientId: _f$recipientId,
    #dependencies: _f$dependencies,
  };

  @override
  final String discriminatorKey = 'kind';
  @override
  final dynamic discriminatorValue = 'Delivery';
  @override
  late final ClassMapperBase superMapper =
      HistoryOperationMapper.ensureInitialized();

  static Delivery _instantiate(DecodingData data) {
    throw MapperException.missingSubclass(
      'Delivery',
      'kind',
      '${data.value['kind']}',
    );
  }

  @override
  final Function instantiate = _instantiate;

  static Delivery fromMap(Map<String, dynamic> map) {
    return ensureInitialized().decodeMap<Delivery>(map);
  }

  static Delivery fromJson(String json) {
    return ensureInitialized().decodeJson<Delivery>(json);
  }
}

mixin DeliveryMappable {
  String toJson();
  Map<String, dynamic> toMap();
}

class WorkerAssignmentMapper extends ClassMapperBase<WorkerAssignment> {
  WorkerAssignmentMapper._();

  static WorkerAssignmentMapper? _instance;
  static WorkerAssignmentMapper ensureInitialized() {
    if (_instance == null) {
      MapperContainer.globals.use(_instance = WorkerAssignmentMapper._());
    }
    return _instance!;
  }

  @override
  final String id = 'WorkerAssignment';

  static String _$id(WorkerAssignment v) => v.id;
  static const Field<WorkerAssignment, String> _f$id = Field('id', _$id);
  static String _$name(WorkerAssignment v) => v.name;
  static const Field<WorkerAssignment, String> _f$name = Field('name', _$name);

  @override
  final MappableFields<WorkerAssignment> fields = const {
    #id: _f$id,
    #name: _f$name,
  };

  static WorkerAssignment _instantiate(DecodingData data) {
    return WorkerAssignment(id: data.dec(_f$id), name: data.dec(_f$name));
  }

  @override
  final Function instantiate = _instantiate;

  static WorkerAssignment fromMap(Map<String, dynamic> map) {
    return ensureInitialized().decodeMap<WorkerAssignment>(map);
  }

  static WorkerAssignment fromJson(String json) {
    return ensureInitialized().decodeJson<WorkerAssignment>(json);
  }
}

mixin WorkerAssignmentMappable {
  String toJson() {
    return WorkerAssignmentMapper.ensureInitialized()
        .encodeJson<WorkerAssignment>(this as WorkerAssignment);
  }

  Map<String, dynamic> toMap() {
    return WorkerAssignmentMapper.ensureInitialized()
        .encodeMap<WorkerAssignment>(this as WorkerAssignment);
  }
}

class MessageDeliveryMapper extends SubClassMapperBase<MessageDelivery> {
  MessageDeliveryMapper._();

  static MessageDeliveryMapper? _instance;
  static MessageDeliveryMapper ensureInitialized() {
    if (_instance == null) {
      MapperContainer.globals.use(_instance = MessageDeliveryMapper._());
      DeliveryMapper.ensureInitialized().addSubMapper(_instance!);
      AgentMessageMapper.ensureInitialized();
      WorkerAssignmentMapper.ensureInitialized();
    }
    return _instance!;
  }

  @override
  final String id = 'MessageDelivery';

  static String _$id(MessageDelivery v) => v.id;
  static const Field<MessageDelivery, String> _f$id = Field('id', _$id);
  static String _$agentId(MessageDelivery v) => v.agentId;
  static const Field<MessageDelivery, String> _f$agentId = Field(
    'agentId',
    _$agentId,
  );
  static String _$producerId(MessageDelivery v) => v.producerId;
  static const Field<MessageDelivery, String> _f$producerId = Field(
    'producerId',
    _$producerId,
  );
  static String _$recipientId(MessageDelivery v) => v.recipientId;
  static const Field<MessageDelivery, String> _f$recipientId = Field(
    'recipientId',
    _$recipientId,
  );
  static AgentMessage _$message(MessageDelivery v) => v.message;
  static const Field<MessageDelivery, AgentMessage> _f$message = Field(
    'message',
    _$message,
  );
  static WorkerAssignment? _$opens(MessageDelivery v) => v.opens;
  static const Field<MessageDelivery, WorkerAssignment> _f$opens = Field(
    'opens',
    _$opens,
    opt: true,
  );
  static String? _$targetAssignmentId(MessageDelivery v) =>
      v.targetAssignmentId;
  static const Field<MessageDelivery, String> _f$targetAssignmentId = Field(
    'targetAssignmentId',
    _$targetAssignmentId,
    opt: true,
  );
  static Set<String> _$dependencies(MessageDelivery v) => v.dependencies;
  static const Field<MessageDelivery, Set<String>> _f$dependencies = Field(
    'dependencies',
    _$dependencies,
    opt: true,
    def: const {},
  );

  @override
  final MappableFields<MessageDelivery> fields = const {
    #id: _f$id,
    #agentId: _f$agentId,
    #producerId: _f$producerId,
    #recipientId: _f$recipientId,
    #message: _f$message,
    #opens: _f$opens,
    #targetAssignmentId: _f$targetAssignmentId,
    #dependencies: _f$dependencies,
  };

  @override
  final String discriminatorKey = 'kind';
  @override
  final dynamic discriminatorValue = 'message';
  @override
  late final ClassMapperBase superMapper = DeliveryMapper.ensureInitialized();

  static MessageDelivery _instantiate(DecodingData data) {
    return MessageDelivery(
      id: data.dec(_f$id),
      agentId: data.dec(_f$agentId),
      producerId: data.dec(_f$producerId),
      recipientId: data.dec(_f$recipientId),
      message: data.dec(_f$message),
      opens: data.dec(_f$opens),
      targetAssignmentId: data.dec(_f$targetAssignmentId),
      dependencies: data.dec(_f$dependencies),
    );
  }

  @override
  final Function instantiate = _instantiate;

  static MessageDelivery fromMap(Map<String, dynamic> map) {
    return ensureInitialized().decodeMap<MessageDelivery>(map);
  }

  static MessageDelivery fromJson(String json) {
    return ensureInitialized().decodeJson<MessageDelivery>(json);
  }
}

mixin MessageDeliveryMappable {
  String toJson() {
    return MessageDeliveryMapper.ensureInitialized()
        .encodeJson<MessageDelivery>(this as MessageDelivery);
  }

  Map<String, dynamic> toMap() {
    return MessageDeliveryMapper.ensureInitialized().encodeMap<MessageDelivery>(
      this as MessageDelivery,
    );
  }
}

class ReportDeliveryMapper extends SubClassMapperBase<ReportDelivery> {
  ReportDeliveryMapper._();

  static ReportDeliveryMapper? _instance;
  static ReportDeliveryMapper ensureInitialized() {
    if (_instance == null) {
      MapperContainer.globals.use(_instance = ReportDeliveryMapper._());
      DeliveryMapper.ensureInitialized().addSubMapper(_instance!);
      DeliveredJobReportMapper.ensureInitialized();
    }
    return _instance!;
  }

  @override
  final String id = 'ReportDelivery';

  static String _$id(ReportDelivery v) => v.id;
  static const Field<ReportDelivery, String> _f$id = Field('id', _$id);
  static String _$agentId(ReportDelivery v) => v.agentId;
  static const Field<ReportDelivery, String> _f$agentId = Field(
    'agentId',
    _$agentId,
  );
  static String _$producerId(ReportDelivery v) => v.producerId;
  static const Field<ReportDelivery, String> _f$producerId = Field(
    'producerId',
    _$producerId,
  );
  static String _$recipientId(ReportDelivery v) => v.recipientId;
  static const Field<ReportDelivery, String> _f$recipientId = Field(
    'recipientId',
    _$recipientId,
  );
  static DeliveredJobReport _$report(ReportDelivery v) => v.report;
  static const Field<ReportDelivery, DeliveredJobReport> _f$report = Field(
    'report',
    _$report,
  );
  static Set<String> _$dependencies(ReportDelivery v) => v.dependencies;
  static const Field<ReportDelivery, Set<String>> _f$dependencies = Field(
    'dependencies',
    _$dependencies,
    opt: true,
    def: const {},
  );

  @override
  final MappableFields<ReportDelivery> fields = const {
    #id: _f$id,
    #agentId: _f$agentId,
    #producerId: _f$producerId,
    #recipientId: _f$recipientId,
    #report: _f$report,
    #dependencies: _f$dependencies,
  };

  @override
  final String discriminatorKey = 'kind';
  @override
  final dynamic discriminatorValue = 'report';
  @override
  late final ClassMapperBase superMapper = DeliveryMapper.ensureInitialized();

  static ReportDelivery _instantiate(DecodingData data) {
    return ReportDelivery(
      id: data.dec(_f$id),
      agentId: data.dec(_f$agentId),
      producerId: data.dec(_f$producerId),
      recipientId: data.dec(_f$recipientId),
      report: data.dec(_f$report),
      dependencies: data.dec(_f$dependencies),
    );
  }

  @override
  final Function instantiate = _instantiate;

  static ReportDelivery fromMap(Map<String, dynamic> map) {
    return ensureInitialized().decodeMap<ReportDelivery>(map);
  }

  static ReportDelivery fromJson(String json) {
    return ensureInitialized().decodeJson<ReportDelivery>(json);
  }
}

mixin ReportDeliveryMappable {
  String toJson() {
    return ReportDeliveryMapper.ensureInitialized().encodeJson<ReportDelivery>(
      this as ReportDelivery,
    );
  }

  Map<String, dynamic> toMap() {
    return ReportDeliveryMapper.ensureInitialized().encodeMap<ReportDelivery>(
      this as ReportDelivery,
    );
  }
}

class AssignmentStopMapper extends SubClassMapperBase<AssignmentStop> {
  AssignmentStopMapper._();

  static AssignmentStopMapper? _instance;
  static AssignmentStopMapper ensureInitialized() {
    if (_instance == null) {
      MapperContainer.globals.use(_instance = AssignmentStopMapper._());
      HistoryOperationMapper.ensureInitialized().addSubMapper(_instance!);
      ToolCallIdentityMapper.ensureInitialized();
    }
    return _instance!;
  }

  @override
  final String id = 'AssignmentStop';

  static String _$id(AssignmentStop v) => v.id;
  static const Field<AssignmentStop, String> _f$id = Field('id', _$id);
  static String _$agentId(AssignmentStop v) => v.agentId;
  static const Field<AssignmentStop, String> _f$agentId = Field(
    'agentId',
    _$agentId,
  );
  static String _$assignmentId(AssignmentStop v) => v.assignmentId;
  static const Field<AssignmentStop, String> _f$assignmentId = Field(
    'assignmentId',
    _$assignmentId,
  );
  static Set<String> _$dependencies(AssignmentStop v) => v.dependencies;
  static const Field<AssignmentStop, Set<String>> _f$dependencies = Field(
    'dependencies',
    _$dependencies,
  );
  static ToolCallIdentity? _$caller(AssignmentStop v) => v.caller;
  static const Field<AssignmentStop, ToolCallIdentity> _f$caller = Field(
    'caller',
    _$caller,
    opt: true,
  );

  @override
  final MappableFields<AssignmentStop> fields = const {
    #id: _f$id,
    #agentId: _f$agentId,
    #assignmentId: _f$assignmentId,
    #dependencies: _f$dependencies,
    #caller: _f$caller,
  };

  @override
  final String discriminatorKey = 'kind';
  @override
  final dynamic discriminatorValue = 'stop';
  @override
  late final ClassMapperBase superMapper =
      HistoryOperationMapper.ensureInitialized();

  static AssignmentStop _instantiate(DecodingData data) {
    return AssignmentStop(
      id: data.dec(_f$id),
      agentId: data.dec(_f$agentId),
      assignmentId: data.dec(_f$assignmentId),
      dependencies: data.dec(_f$dependencies),
      caller: data.dec(_f$caller),
    );
  }

  @override
  final Function instantiate = _instantiate;

  static AssignmentStop fromMap(Map<String, dynamic> map) {
    return ensureInitialized().decodeMap<AssignmentStop>(map);
  }

  static AssignmentStop fromJson(String json) {
    return ensureInitialized().decodeJson<AssignmentStop>(json);
  }
}

mixin AssignmentStopMappable {
  String toJson() {
    return AssignmentStopMapper.ensureInitialized().encodeJson<AssignmentStop>(
      this as AssignmentStop,
    );
  }

  Map<String, dynamic> toMap() {
    return AssignmentStopMapper.ensureInitialized().encodeMap<AssignmentStop>(
      this as AssignmentStop,
    );
  }
}

class HistoryEffectMapper extends SubClassMapperBase<HistoryEffect> {
  HistoryEffectMapper._();

  static HistoryEffectMapper? _instance;
  static HistoryEffectMapper ensureInitialized() {
    if (_instance == null) {
      MapperContainer.globals.use(_instance = HistoryEffectMapper._());
      HistoryOperationMapper.ensureInitialized().addSubMapper(_instance!);
    }
    return _instance!;
  }

  @override
  final String id = 'HistoryEffect';

  static String _$id(HistoryEffect v) => v.id;
  static const Field<HistoryEffect, String> _f$id = Field('id', _$id);
  static String _$agentId(HistoryEffect v) => v.agentId;
  static const Field<HistoryEffect, String> _f$agentId = Field(
    'agentId',
    _$agentId,
  );
  static String _$originId(HistoryEffect v) => v.originId;
  static const Field<HistoryEffect, String> _f$originId = Field(
    'originId',
    _$originId,
  );
  static Set<String> _$dependencies(HistoryEffect v) => v.dependencies;
  static const Field<HistoryEffect, Set<String>> _f$dependencies = Field(
    'dependencies',
    _$dependencies,
    opt: true,
    def: const {},
  );

  @override
  final MappableFields<HistoryEffect> fields = const {
    #id: _f$id,
    #agentId: _f$agentId,
    #originId: _f$originId,
    #dependencies: _f$dependencies,
  };

  @override
  final String discriminatorKey = 'kind';
  @override
  final dynamic discriminatorValue = 'effect';
  @override
  late final ClassMapperBase superMapper =
      HistoryOperationMapper.ensureInitialized();

  static HistoryEffect _instantiate(DecodingData data) {
    return HistoryEffect(
      id: data.dec(_f$id),
      agentId: data.dec(_f$agentId),
      originId: data.dec(_f$originId),
      dependencies: data.dec(_f$dependencies),
    );
  }

  @override
  final Function instantiate = _instantiate;

  static HistoryEffect fromMap(Map<String, dynamic> map) {
    return ensureInitialized().decodeMap<HistoryEffect>(map);
  }

  static HistoryEffect fromJson(String json) {
    return ensureInitialized().decodeJson<HistoryEffect>(json);
  }
}

mixin HistoryEffectMappable {
  String toJson() {
    return HistoryEffectMapper.ensureInitialized().encodeJson<HistoryEffect>(
      this as HistoryEffect,
    );
  }

  Map<String, dynamic> toMap() {
    return HistoryEffectMapper.ensureInitialized().encodeMap<HistoryEffect>(
      this as HistoryEffect,
    );
  }
}

