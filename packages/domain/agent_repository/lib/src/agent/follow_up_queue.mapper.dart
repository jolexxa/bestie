// coverage:ignore-file
// GENERATED CODE - DO NOT MODIFY BY HAND
// dart format off
// ignore_for_file: type=lint
// ignore_for_file: invalid_use_of_protected_member
// ignore_for_file: unused_element, unnecessary_cast, override_on_non_overriding_member
// ignore_for_file: strict_raw_type, inference_failure_on_untyped_parameter

part of 'follow_up_queue.dart';

class FollowUpMapper extends ClassMapperBase<FollowUp> {
  FollowUpMapper._();

  static FollowUpMapper? _instance;
  static FollowUpMapper ensureInitialized() {
    if (_instance == null) {
      MapperContainer.globals.use(_instance = FollowUpMapper._());
      JobReportFollowUpMapper.ensureInitialized();
      AgentMessageFollowUpMapper.ensureInitialized();
    }
    return _instance!;
  }

  @override
  final String id = 'FollowUp';

  @override
  final MappableFields<FollowUp> fields = const {};

  static FollowUp _instantiate(DecodingData data) {
    throw MapperException.missingConstructor('FollowUp');
  }

  @override
  final Function instantiate = _instantiate;
}

mixin FollowUpMappable {}

class JobReportFollowUpMapper extends ClassMapperBase<JobReportFollowUp> {
  JobReportFollowUpMapper._();

  static JobReportFollowUpMapper? _instance;
  static JobReportFollowUpMapper ensureInitialized() {
    if (_instance == null) {
      MapperContainer.globals.use(_instance = JobReportFollowUpMapper._());
      FollowUpMapper.ensureInitialized();
      DeliveredJobReportMapper.ensureInitialized();
    }
    return _instance!;
  }

  @override
  final String id = 'JobReportFollowUp';

  static DeliveredJobReport _$report(JobReportFollowUp v) => v.report;
  static const Field<JobReportFollowUp, DeliveredJobReport> _f$report = Field(
    'report',
    _$report,
  );

  @override
  final MappableFields<JobReportFollowUp> fields = const {#report: _f$report};

  static JobReportFollowUp _instantiate(DecodingData data) {
    return JobReportFollowUp(data.dec(_f$report));
  }

  @override
  final Function instantiate = _instantiate;
}

mixin JobReportFollowUpMappable {
  @override
  String toString() {
    return JobReportFollowUpMapper.ensureInitialized().stringifyValue(
      this as JobReportFollowUp,
    );
  }

  @override
  bool operator ==(Object other) {
    return JobReportFollowUpMapper.ensureInitialized().equalsValue(
      this as JobReportFollowUp,
      other,
    );
  }

  @override
  int get hashCode {
    return JobReportFollowUpMapper.ensureInitialized().hashValue(
      this as JobReportFollowUp,
    );
  }
}

class AgentMessageFollowUpMapper extends ClassMapperBase<AgentMessageFollowUp> {
  AgentMessageFollowUpMapper._();

  static AgentMessageFollowUpMapper? _instance;
  static AgentMessageFollowUpMapper ensureInitialized() {
    if (_instance == null) {
      MapperContainer.globals.use(_instance = AgentMessageFollowUpMapper._());
      FollowUpMapper.ensureInitialized();
      AgentMessageMapper.ensureInitialized();
    }
    return _instance!;
  }

  @override
  final String id = 'AgentMessageFollowUp';

  static AgentMessage _$message(AgentMessageFollowUp v) => v.message;
  static const Field<AgentMessageFollowUp, AgentMessage> _f$message = Field(
    'message',
    _$message,
  );

  @override
  final MappableFields<AgentMessageFollowUp> fields = const {
    #message: _f$message,
  };

  static AgentMessageFollowUp _instantiate(DecodingData data) {
    return AgentMessageFollowUp(data.dec(_f$message));
  }

  @override
  final Function instantiate = _instantiate;
}

mixin AgentMessageFollowUpMappable {
  @override
  String toString() {
    return AgentMessageFollowUpMapper.ensureInitialized().stringifyValue(
      this as AgentMessageFollowUp,
    );
  }

  @override
  bool operator ==(Object other) {
    return AgentMessageFollowUpMapper.ensureInitialized().equalsValue(
      this as AgentMessageFollowUp,
      other,
    );
  }

  @override
  int get hashCode {
    return AgentMessageFollowUpMapper.ensureInitialized().hashValue(
      this as AgentMessageFollowUp,
    );
  }
}

class UserDraftMapper extends ClassMapperBase<UserDraft> {
  UserDraftMapper._();

  static UserDraftMapper? _instance;
  static UserDraftMapper ensureInitialized() {
    if (_instance == null) {
      MapperContainer.globals.use(_instance = UserDraftMapper._());
      MessageOriginMapper.ensureInitialized();
    }
    return _instance!;
  }

  @override
  final String id = 'UserDraft';

  static String _$text(UserDraft v) => v.text;
  static const Field<UserDraft, String> _f$text = Field('text', _$text);
  static MessageOrigin _$origin(UserDraft v) => v.origin;
  static const Field<UserDraft, MessageOrigin> _f$origin = Field(
    'origin',
    _$origin,
    opt: true,
    def: MessageOrigin.written,
  );

  @override
  final MappableFields<UserDraft> fields = const {
    #text: _f$text,
    #origin: _f$origin,
  };

  static UserDraft _instantiate(DecodingData data) {
    return UserDraft(data.dec(_f$text), origin: data.dec(_f$origin));
  }

  @override
  final Function instantiate = _instantiate;
}

mixin UserDraftMappable {
  @override
  String toString() {
    return UserDraftMapper.ensureInitialized().stringifyValue(
      this as UserDraft,
    );
  }

  @override
  bool operator ==(Object other) {
    return UserDraftMapper.ensureInitialized().equalsValue(
      this as UserDraft,
      other,
    );
  }

  @override
  int get hashCode {
    return UserDraftMapper.ensureInitialized().hashValue(this as UserDraft);
  }
}

class FollowUpQueueStateMapper extends ClassMapperBase<FollowUpQueueState> {
  FollowUpQueueStateMapper._();

  static FollowUpQueueStateMapper? _instance;
  static FollowUpQueueStateMapper ensureInitialized() {
    if (_instance == null) {
      MapperContainer.globals.use(_instance = FollowUpQueueStateMapper._());
      FollowUpMapper.ensureInitialized();
      UserDraftMapper.ensureInitialized();
    }
    return _instance!;
  }

  @override
  final String id = 'FollowUpQueueState';

  static List<FollowUp> _$waiting(FollowUpQueueState v) => v.waiting;
  static const Field<FollowUpQueueState, List<FollowUp>> _f$waiting = Field(
    'waiting',
    _$waiting,
  );
  static List<UserDraft> _$drafts(FollowUpQueueState v) => v.drafts;
  static const Field<FollowUpQueueState, List<UserDraft>> _f$drafts = Field(
    'drafts',
    _$drafts,
    opt: true,
    def: const [],
  );

  @override
  final MappableFields<FollowUpQueueState> fields = const {
    #waiting: _f$waiting,
    #drafts: _f$drafts,
  };

  static FollowUpQueueState _instantiate(DecodingData data) {
    return FollowUpQueueState(
      waiting: data.dec(_f$waiting),
      drafts: data.dec(_f$drafts),
    );
  }

  @override
  final Function instantiate = _instantiate;
}

mixin FollowUpQueueStateMappable {
  @override
  String toString() {
    return FollowUpQueueStateMapper.ensureInitialized().stringifyValue(
      this as FollowUpQueueState,
    );
  }

  @override
  bool operator ==(Object other) {
    return FollowUpQueueStateMapper.ensureInitialized().equalsValue(
      this as FollowUpQueueState,
      other,
    );
  }

  @override
  int get hashCode {
    return FollowUpQueueStateMapper.ensureInitialized().hashValue(
      this as FollowUpQueueState,
    );
  }
}

