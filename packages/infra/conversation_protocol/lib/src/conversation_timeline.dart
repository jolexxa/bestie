import 'package:agent_runtime_protocol/agent_runtime_protocol.dart' show Role;
import 'package:conversation_protocol/src/timeline_item.dart';
import 'package:conversation_protocol/src/voice.dart';
import 'package:intentions/intentions.dart';

/// One prompt and everything the agent did in answer to it: the rows that
/// share the `responseId` the session gave the turn, plus any marker that
/// landed among them.
@model
final class ConversationTurn {
  const ConversationTurn({
    required this.responseId,
    required this.firstIndex,
    required this.lastIndex,
    required this.promptIndex,
    required this.stepIndices,
    required this.replyIndex,
    required this.running,
  });

  final int responseId;

  /// The turn's first and last rows.
  final int firstIndex;
  final int lastIndex;

  /// The user message that opened the turn, or null when job reports alone
  /// did.
  final int? promptIndex;

  /// Every row of the turn but the prompt and the reply, in order.
  final List<int> stepIndices;

  /// The last assistant message, or null while none has landed.
  final int? replyIndex;

  /// Whether any row of the turn is still going.
  final bool running;
}

/// Consecutive rows in one voice: where the chat labels once, spins once,
/// and breaks for a marker.
@model
final class VoiceRun {
  const VoiceRun({
    required this.voice,
    required this.firstIndex,
    required this.lastIndex,
    required this.running,
  });

  final Voice voice;
  final int firstIndex;
  final int lastIndex;

  /// Whether any row of the run is still going.
  final bool running;
}

/// Chat rows with the turns they fall into and the runs they draw as, built
/// in one pass so nothing above re-derives either.
@model
final class ConversationTimeline {
  factory ConversationTimeline.of(List<TimelineItem> items) =>
      _TimelineBuilder(items).build();

  const ConversationTimeline._({
    required this.items,
    required this.turns,
    required this.runs,
    required List<int> turnIndices,
    required List<int> runIndices,
  }) : _turnIndices = turnIndices,
       _runIndices = runIndices;

  static const empty = ConversationTimeline._(
    items: [],
    turns: [],
    runs: [],
    turnIndices: [],
    runIndices: [],
  );

  final List<TimelineItem> items;

  /// In order; a row before the first turn belongs to none.
  final List<ConversationTurn> turns;

  /// In order; a marker row belongs to none.
  final List<VoiceRun> runs;

  final List<int> _turnIndices;
  final List<int> _runIndices;

  bool get isEmpty => items.isEmpty;

  int get length => items.length;

  /// The turn the row at [index] belongs to, if any.
  ConversationTurn? turnOf(int index) {
    final at = _turnIndices[index];
    return at < 0 ? null : turns[at];
  }

  /// The run the row at [index] belongs to, if any.
  VoiceRun? runOf(int index) {
    final at = _runIndices[index];
    return at < 0 ? null : runs[at];
  }

  /// Whether the row at [index] is the user message that opened its turn.
  bool opensTurn(int index) => turnOf(index)?.promptIndex == index;

  /// Whether [index] and [other] are rows of one run.
  bool sharesRun(int index, int other) {
    if (other < 0 || other >= _runIndices.length) return false;
    final run = _runIndices[index];
    return run >= 0 && run == _runIndices[other];
  }

  /// The last turn while it is still going.
  ConversationTurn? get live =>
      turns.isNotEmpty && turns.last.running ? turns.last : null;
}

/// Walks the rows once, closing a turn where the `responseId` changes and a
/// run where the voice does.
final class _TimelineBuilder {
  _TimelineBuilder(this.items)
    : turnIndices = List.filled(items.length, -1),
      runIndices = List.filled(items.length, -1);

  final List<TimelineItem> items;
  final List<ConversationTurn> turns = [];
  final List<VoiceRun> runs = [];
  final List<int> turnIndices;
  final List<int> runIndices;

  ConversationTimeline build() {
    _foldTurns();
    _foldRuns();
    return ConversationTimeline._(
      items: items,
      turns: turns,
      runs: runs,
      turnIndices: turnIndices,
      runIndices: runIndices,
    );
  }

  void _foldTurns() {
    _OpenTurn? open;
    for (final (index, item) in items.indexed) {
      final responseId = item.responseId;
      if (responseId == null) {
        open?.trailing.add(index);
        continue;
      }
      if (open != null && open.responseId != responseId) {
        _closeTurn(open);
        open = null;
      }
      open ??= _OpenTurn(responseId);
      open.add(index, item);
    }
    if (open != null) _closeTurn(open);
  }

  /// A marker after the turn's last keyed row belongs to it only while the
  /// turn is still going; once settled, what follows is between turns.
  void _closeTurn(_OpenTurn open) {
    final running = [
      ...open.members,
      ...open.trailing,
    ].any((index) => items[index].live);
    final members = [...open.members, if (running) ...open.trailing];
    final turn = ConversationTurn(
      responseId: open.responseId,
      firstIndex: members.first,
      lastIndex: members.last,
      promptIndex: open.promptIndex,
      stepIndices: [
        for (final index in members)
          if (index != open.promptIndex && index != open.replyIndex) index,
      ],
      replyIndex: open.replyIndex,
      running: running,
    );
    for (final index in members) {
      turnIndices[index] = turns.length;
    }
    turns.add(turn);
  }

  void _foldRuns() {
    var start = 0;
    while (start < items.length) {
      final voice = items[start].voice;
      if (voice == null) {
        start++;
        continue;
      }
      var end = start;
      while (end + 1 < items.length && items[end + 1].voice == voice) {
        end++;
      }
      final running = items.getRange(start, end + 1).any((item) => item.live);
      for (var index = start; index <= end; index++) {
        runIndices[index] = runs.length;
      }
      runs.add(
        VoiceRun(
          voice: voice,
          firstIndex: start,
          lastIndex: end,
          running: running,
        ),
      );
      start = end + 1;
    }
  }
}

/// A turn still taking rows.
final class _OpenTurn {
  _OpenTurn(this.responseId);

  final int responseId;

  /// Rows taken so far, in order.
  final List<int> members = [];

  /// Markers after the last keyed row, not yet known to be the turn's.
  final List<int> trailing = [];

  int? promptIndex;
  int? replyIndex;

  void add(int index, TimelineItem item) {
    members
      ..addAll(trailing)
      ..add(index);
    trailing.clear();
    if (item is! MessageTimelineItem) return;
    switch (item.role) {
      case Role.user:
        promptIndex ??= index;
      case Role.assistant:
        replyIndex = index;
      case Role.system || Role.tool:
        break;
    }
  }
}
