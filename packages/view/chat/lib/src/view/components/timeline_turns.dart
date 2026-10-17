import 'package:conversation_protocol/conversation_protocol.dart';
import 'package:intentions/intentions.dart';
import 'package:nocterm/nocterm.dart' show UnicodeWidth;

/// Who a timeline row speaks for.
@model
enum Speaker {
  user('YOU'),
  bestie('BESTIE'),
  system('SYSTEM');

  const Speaker(this.label);

  /// The display-tier label the row hangs or runs in.
  final String label;

  /// Cells the widest label takes; every label column is this wide.
  static final int labelWidth = values
      .map((speaker) => UnicodeWidth.stringWidth(speaker.label))
      .reduce((widest, width) => width > widest ? width : widest);
}

/// Who a row speaks for, and how it draws.
extension TimelineItemSpeaker on TimelineItem {
  /// The speaker this row belongs to, or null for a marker, which breaks a
  /// turn.
  Speaker? get speaker => switch (this) {
    MessageTimelineItem(:final role) => switch (role) {
      Role.user => Speaker.user,
      Role.assistant => Speaker.bestie,
      Role.system || Role.tool => Speaker.system,
    },
    ActivityStubTimelineItem() ||
    ToolCallDraftTimelineItem() ||
    JobReportTimelineItem() => Speaker.bestie,
    NoticeTimelineItem() => Speaker.system,
    ModelCardTimelineItem() || CompactionMarkerTimelineItem() => null,
  };

  /// Whether this row draws as a single row: stubs, drafts and markers.
  bool get oneLine => switch (this) {
    MessageTimelineItem() || NoticeTimelineItem() => false,
    ActivityStubTimelineItem() ||
    ToolCallDraftTimelineItem() ||
    JobReportTimelineItem() ||
    ModelCardTimelineItem() ||
    CompactionMarkerTimelineItem() => true,
  };

  /// Whether this row is still going. Markers have no speaker, so a turn
  /// never asks them.
  bool get live => switch (this) {
    MessageTimelineItem(:final running) => running,
    BackgroundJobTimelineItem(:final settled) => settled == null,
    ActivityStubTimelineItem(:final running) => running,
    ToolCallDraftTimelineItem() => true,
    _ => false,
  };
}

/// The turns a timeline falls into: runs of rows with one speaker.
extension TimelineTurns on List<TimelineItem> {
  /// The speaker whose turn opens at [index], or null when the row continues
  /// the turn above it or is a marker.
  Speaker? turnStartAt(int index) {
    final speaker = this[index].speaker;
    if (speaker == null) return null;
    if (index > 0 && this[index - 1].speaker == speaker) return null;
    return speaker;
  }

  /// Whether anything in the turn [index] belongs to is still going.
  bool turnRunningAt(int index) {
    final speaker = this[index].speaker;
    if (speaker == null) return false;
    var first = index;
    while (first > 0 && this[first - 1].speaker == speaker) {
      first--;
    }
    for (var at = first; at < length; at++) {
      if (this[at].speaker != speaker) break;
      if (this[at].live) return true;
    }
    return false;
  }

  /// Whether a blank row separates [index] from the row above it. One-line
  /// rows of the same turn stack; everything else gets the gap.
  bool gapAbove(int index) {
    if (index == 0) return false;
    final item = this[index];
    final previous = this[index - 1];
    final stacked =
        item.oneLine &&
        previous.oneLine &&
        item.speaker != null &&
        item.speaker == previous.speaker;
    return !stacked;
  }
}
