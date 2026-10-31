import 'package:agent_runtime_protocol/agent_runtime_protocol.dart' show Role;
import 'package:conversation_protocol/src/timeline_item.dart';
import 'package:intentions/intentions.dart';

/// Who a timeline row speaks for.
@model
enum TimelineRole { user, agent, system }

/// Who a row speaks for, and whether it is still going.
extension TimelineItemRole on TimelineItem {
  /// The role of this row, or null for a marker, which speaks for no one.
  TimelineRole? get timelineRole => switch (this) {
    MessageTimelineItem(:final role) => switch (role) {
      Role.user => TimelineRole.user,
      Role.assistant => TimelineRole.agent,
      Role.system || Role.tool => TimelineRole.system,
    },
    ActivityStubTimelineItem() ||
    ToolCallDraftTimelineItem() ||
    JobReportTimelineItem() ||
    AgentMessageTimelineItem() => TimelineRole.agent,
    NoticeTimelineItem() => TimelineRole.system,
    ModelCardTimelineItem() || CompactionMarkerTimelineItem() => null,
  };

  /// Whether this row is still going.
  bool get live => switch (this) {
    MessageTimelineItem(:final running) => running,
    BackgroundJobTimelineItem(:final settled) => settled == null,
    ActivityStubTimelineItem(:final running) => running,
    CompactionMarkerTimelineItem(:final running) => running,
    ToolCallDraftTimelineItem() => true,
    NoticeTimelineItem() || ModelCardTimelineItem() => false,
    JobReportTimelineItem() || AgentMessageTimelineItem() => false,
  };
}
