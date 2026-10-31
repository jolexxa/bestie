import 'dart:math' as math;

import 'package:conversation_protocol/conversation_protocol.dart';
import 'package:nocterm/nocterm.dart' show UnicodeWidth;

/// What each role is called in the chat.
extension SpanRoleLabel on TimelineRole {
  String get label => switch (this) {
    TimelineRole.user => 'YOU',
    TimelineRole.agent => 'BESTIE',
    TimelineRole.system => 'SYSTEM',
  };

  /// Cells the widest label takes; every label column is this wide.
  static final int width = TimelineRole.values
      .map((role) => UnicodeWidth.stringWidth(role.label))
      .reduce(math.max);
}

/// How a row draws.
extension TimelineItemShape on TimelineItem {
  /// Whether this row draws as a single row: stubs, drafts and markers.
  bool get oneLine => switch (this) {
    MessageTimelineItem() || NoticeTimelineItem() => false,
    ActivityStubTimelineItem() ||
    ToolCallDraftTimelineItem() ||
    JobReportTimelineItem() ||
    AgentMessageTimelineItem() ||
    ModelCardTimelineItem() ||
    CompactionMarkerTimelineItem() => true,
  };
}

/// How the chat labels, spins and spaces its rows, read off the spans.
extension TimelineDrawing on ConversationTimeline {
  /// The role whose span opens at [index], or null when the row continues
  /// one or is a marker.
  TimelineRole? labelAt(int index) {
    final span = spanOf(index);
    return span != null && span.firstIndex == index ? span.role : null;
  }

  /// Whether the spinner slot beside [index] spins: the label row of a span
  /// that is still going.
  bool spinsAt(int index) {
    final span = spanOf(index);
    return span != null && span.firstIndex == index && span.running;
  }

  /// Whether a blank row separates [index] from the row above it: anything
  /// but a stub stacked on another of its own role.
  bool gapAbove(int index) {
    if (index == 0) return false;
    final item = items[index];
    final previous = items[index - 1];
    final stacked =
        item.oneLine &&
        previous.oneLine &&
        item.timelineRole != null &&
        item.timelineRole == previous.timelineRole;
    return !stacked;
  }
}
