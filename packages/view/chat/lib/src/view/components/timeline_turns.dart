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

/// The turns a timeline falls into: runs of rows with one speaker, worked
/// out once so every question about them is a lookup.
@model
final class TimelineTurns {
  factory TimelineTurns(List<TimelineItem> items) {
    final first = List.filled(items.length, 0);
    final last = List.filled(items.length, 0);
    final running = List.filled(items.length, false);
    var start = 0;
    while (start < items.length) {
      final speaker = items[start].speaker;
      var end = start;
      while (speaker != null &&
          end + 1 < items.length &&
          items[end + 1].speaker == speaker) {
        end++;
      }
      final live =
          speaker != null &&
          items.getRange(start, end + 1).any((item) => item.live);
      for (var at = start; at <= end; at++) {
        first[at] = start;
        last[at] = end;
        running[at] = live;
      }
      start = end + 1;
    }
    return TimelineTurns._(items, first, last, running);
  }

  TimelineTurns._(this.items, this._first, this._last, this._running);

  final List<TimelineItem> items;
  final List<int> _first;
  final List<int> _last;
  final List<bool> _running;

  /// The speaker whose turn opens at [index], or null when the row continues
  /// the turn above it or is a marker.
  Speaker? turnStartAt(int index) =>
      _first[index] == index ? items[index].speaker : null;

  /// The first row of the turn [index] belongs to; a marker is its own.
  int turnFirstAt(int index) => _first[index];

  /// The last row of the turn [index] belongs to; a marker is its own.
  int turnLastAt(int index) => _last[index];

  /// Whether [other] belongs to the turn [index] belongs to.
  bool sharesTurn(int index, int other) =>
      items[index].speaker != null && _first[index] == _first[other];

  /// Whether anything in the turn [index] belongs to is still going.
  bool turnRunningAt(int index) => _running[index];

  /// Whether the spinner slot beside [index] spins.
  bool spinsAt(int index) => turnStartAt(index) != null && turnRunningAt(index);

  /// Whether a blank row separates [index] from the row above it.
  bool gapAbove(int index) {
    if (index == 0) return false;
    final item = items[index];
    final previous = items[index - 1];
    final stacked =
        item.oneLine &&
        previous.oneLine &&
        item.speaker != null &&
        item.speaker == previous.speaker;
    return !stacked;
  }
}
