import 'package:agent_runtime_protocol/agent_runtime_protocol.dart' show Role;
import 'package:conversation_protocol/src/agent_name.dart';
import 'package:conversation_protocol/src/timeline_item.dart';
import 'package:intentions/intentions.dart';
import 'package:meta/meta.dart';

/// Who a timeline row speaks for.
@model
sealed class TimelineRole {
  const TimelineRole();

  static const TimelineRole user = UserRole();
  static const TimelineRole agent = AgentRole();
  static const TimelineRole system = SystemRole();
}

/// The person at the keyboard.
@model
final class UserRole extends TimelineRole {
  const UserRole();
}

/// The agent whose timeline this is.
@model
final class AgentRole extends TimelineRole {
  const AgentRole();
}

@model
final class SystemRole extends TimelineRole {
  const SystemRole();
}

/// Another agent, writing in by message.
@model
@immutable
final class PeerRole extends TimelineRole {
  const PeerRole(this.name);

  final AgentName name;

  @override
  bool operator ==(Object other) => other is PeerRole && other.name == name;

  @override
  int get hashCode => name.hashCode;
}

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
    JobReportTimelineItem() => TimelineRole.agent,
    AgentMessageTimelineItem(:final message) => PeerRole(message.name),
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
