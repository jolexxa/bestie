import 'dart:math' as math;

import 'package:conversation_protocol/conversation_protocol.dart';
import 'package:nocterm/nocterm.dart' show UnicodeWidth;

/// What each voice is called in the chat.
extension VoiceLabel on Voice {
  String get label => switch (this) {
    Voice.user => 'YOU',
    Voice.agent => 'BESTIE',
    Voice.system => 'SYSTEM',
  };

  /// Cells the widest label takes; every label column is this wide.
  static final int width = Voice.values
      .map((voice) => UnicodeWidth.stringWidth(voice.label))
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
    ModelCardTimelineItem() ||
    CompactionMarkerTimelineItem() => true,
  };
}

/// How the chat labels, spins and spaces its rows, read off the runs.
extension TimelineDrawing on ConversationTimeline {
  /// The voice whose run opens at [index], or null when the row continues
  /// one or is a marker.
  Voice? labelAt(int index) {
    final run = runOf(index);
    return run != null && run.firstIndex == index ? run.voice : null;
  }

  /// Whether the spinner slot beside [index] spins: the label row of a run
  /// that is still going.
  bool spinsAt(int index) {
    final run = runOf(index);
    return run != null && run.firstIndex == index && run.running;
  }

  /// Whether a blank row separates [index] from the row above it: anything
  /// but a stub stacked on another of its own voice.
  bool gapAbove(int index) {
    if (index == 0) return false;
    final item = items[index];
    final previous = items[index - 1];
    final stacked =
        item.oneLine &&
        previous.oneLine &&
        item.voice != null &&
        item.voice == previous.voice;
    return !stacked;
  }
}
