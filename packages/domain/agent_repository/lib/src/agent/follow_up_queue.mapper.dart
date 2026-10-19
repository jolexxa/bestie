// coverage:ignore-file
// GENERATED CODE - DO NOT MODIFY BY HAND
// dart format off
// ignore_for_file: type=lint
// ignore_for_file: invalid_use_of_protected_member
// ignore_for_file: unused_element, unnecessary_cast, override_on_non_overriding_member
// ignore_for_file: strict_raw_type, inference_failure_on_untyped_parameter

part of 'follow_up_queue.dart';

class FollowUpQueueStateMapper extends ClassMapperBase<FollowUpQueueState> {
  FollowUpQueueStateMapper._();

  static FollowUpQueueStateMapper? _instance;
  static FollowUpQueueStateMapper ensureInitialized() {
    if (_instance == null) {
      MapperContainer.globals.use(_instance = FollowUpQueueStateMapper._());
      DeliveredJobReportMapper.ensureInitialized();
    }
    return _instance!;
  }

  @override
  final String id = 'FollowUpQueueState';

  static List<DeliveredJobReport> _$reports(FollowUpQueueState v) => v.reports;
  static const Field<FollowUpQueueState, List<DeliveredJobReport>> _f$reports =
      Field('reports', _$reports);
  static String? _$draft(FollowUpQueueState v) => v.draft;
  static const Field<FollowUpQueueState, String> _f$draft = Field(
    'draft',
    _$draft,
    opt: true,
  );

  @override
  final MappableFields<FollowUpQueueState> fields = const {
    #reports: _f$reports,
    #draft: _f$draft,
  };

  static FollowUpQueueState _instantiate(DecodingData data) {
    return FollowUpQueueState(
      reports: data.dec(_f$reports),
      draft: data.dec(_f$draft),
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

