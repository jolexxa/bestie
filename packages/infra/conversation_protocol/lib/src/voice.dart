import 'package:agent_runtime_protocol/agent_runtime_protocol.dart' show Role;
import 'package:conversation_protocol/src/timeline_item.dart';
import 'package:intentions/intentions.dart';

/// Who a timeline row speaks for.
@model
enum Voice { user, agent, system }

/// Who a row speaks for, and whether it is still going.
extension TimelineItemVoice on TimelineItem {
  /// The voice of this row, or null for a marker, which speaks for no one.
  Voice? get voice => switch (this) {
    MessageTimelineItem(:final role) => switch (role) {
      Role.user => Voice.user,
      Role.assistant => Voice.agent,
      Role.system || Role.tool => Voice.system,
    },
    ActivityStubTimelineItem() ||
    ToolCallDraftTimelineItem() ||
    JobReportTimelineItem() => Voice.agent,
    NoticeTimelineItem() => Voice.system,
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
    JobReportTimelineItem() => false,
  };
}
