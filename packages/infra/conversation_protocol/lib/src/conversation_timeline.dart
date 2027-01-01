import 'dart:collection';

import 'package:agent_runtime_protocol/agent_runtime_protocol.dart' show Role;
import 'package:conversation_protocol/src/timeline_item.dart';
import 'package:conversation_protocol/src/timeline_role.dart';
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

  /// The last assistant message with something to read, or null while none
  /// has landed. A thought alone is a step.
  final int? replyIndex;

  /// Whether any row of the turn is still going.
  final bool running;
}

/// Consecutive rows in one role: where the chat labels once, spins once,
/// and breaks for a marker.
@model
final class RoleSpan {
  const RoleSpan({
    required this.role,
    required this.firstIndex,
    required this.lastIndex,
    required this.running,
  });

  final TimelineRole role;
  final int firstIndex;
  final int lastIndex;

  /// Whether any row of the span is still going.
  final bool running;
}

/// Chat rows grouped by turn and by consecutive roles.
@model
final class ConversationTimeline {
  factory ConversationTimeline.of(List<TimelineItem> items) =>
      empty.withSuffix(items);

  const ConversationTimeline._({
    required this.items,
    required this.turns,
    required this.spans,
    required List<int> turnIndices,
    required List<int> spanIndices,
  }) : _turnIndices = turnIndices,
       _spanIndices = spanIndices;

  static const empty = ConversationTimeline._(
    items: [],
    turns: [],
    spans: [],
    turnIndices: [],
    spanIndices: [],
  );

  final List<TimelineItem> items;

  /// In order; a row before the first turn belongs to none.
  final List<ConversationTurn> turns;

  /// In order; a marker row belongs to none.
  final List<RoleSpan> spans;

  final List<int> _turnIndices;
  final List<int> _spanIndices;

  bool get isEmpty => items.isEmpty;

  int get length => items.length;

  /// Groups just the new rows, sharing the committed rows and their indices.
  /// Each streaming update attaches to the same committed timeline.
  ConversationTimeline withSuffix(List<TimelineItem> rows) =>
      rows.isEmpty ? this : _TimelineBuilder(this, List.of(rows)).build();

  /// The turn the row at [index] belongs to, if any.
  ConversationTurn? turnOf(int index) {
    final at = _turnIndices[index];
    if (at < 0) return null;
    final turn = turns[at];
    return index <= turn.lastIndex ? turn : null;
  }

  /// The span the row at [index] belongs to, if any.
  RoleSpan? spanOf(int index) {
    final at = _spanIndices[index];
    return at < 0 ? null : spans[at];
  }

  /// Whether the row at [index] is the user message that opened its turn.
  bool opensTurn(int index) => turnOf(index)?.promptIndex == index;

  /// Whether [index] and [other] are rows of one span.
  bool sharesSpan(int index, int other) {
    if (other < 0 || other >= _spanIndices.length) return false;
    final span = _spanIndices[index];
    return span >= 0 && span == _spanIndices[other];
  }

  /// The last turn while it is still going.
  ConversationTurn? get live =>
      turns.isNotEmpty && turns.last.running ? turns.last : null;
}

/// Shares the prefix up to the last group that may have changed.
List<T> _join<T>(List<T> prefix, List<T> suffix, {int? retain}) {
  if (suffix.isEmpty) return prefix;
  final length = retain ?? prefix.length;
  if (length == 0) return UnmodifiableListView(suffix);
  return UnmodifiableListView(
    Iterable.generate(
      length + suffix.length,
      (index) => index < length ? prefix[index] : suffix[index - length],
    ),
  );
}

final class _TimelineBuilder {
  _TimelineBuilder(this.prefix, this.items)
    : retainedTurns = prefix.turns.length,
      retainedSpans = prefix.spans.length,
      turnIndices = List.filled(items.length, -1),
      spanIndices = List.filled(items.length, -1);

  final ConversationTimeline prefix;
  final List<TimelineItem> items;
  int retainedTurns;
  int retainedSpans;
  final List<ConversationTurn> turns = [];
  final List<RoleSpan> spans = [];
  final List<int> turnIndices;
  final List<int> spanIndices;

  ConversationTimeline build() {
    _foldTurns();
    _foldSpans();
    return ConversationTimeline._(
      items: _join(prefix.items, items),
      turns: _join(prefix.turns, turns, retain: retainedTurns),
      spans: _join(prefix.spans, spans, retain: retainedSpans),
      turnIndices: _join(prefix._turnIndices, turnIndices),
      spanIndices: _join(prefix._spanIndices, spanIndices),
    );
  }

  void _foldTurns() {
    final previous = prefix.turns.lastOrNull;
    var open = previous == null ? null : _OpenTurn.resume(previous);
    var turnIndex = retainedTurns - 1;
    for (var offset = 0; offset < items.length; offset++) {
      final index = prefix.length + offset;
      final item = items[offset];
      final responseId = item.responseId;
      if (responseId != null && open?.responseId != responseId) {
        if (open != null) _closeTurn(open);
        open = _OpenTurn(responseId, index);
        turnIndex++;
      }
      if (open == null) continue;
      // A trailing marker belongs only if the turn is live or resumes later.
      // Keep its candidate index so a resumed turn can extend over it.
      turnIndices[offset] = turnIndex;
      open.add(index, item);
    }
    if (open != null) _closeTurn(open);
  }

  void _closeTurn(_OpenTurn open) {
    if (open.firstIndex < prefix.length) {
      if (open.lastIndex == prefix.turns.last.lastIndex) return;
      retainedTurns--;
    }
    turns.add(open.finish());
  }

  void _foldSpans() {
    final previous = prefix.spans.lastOrNull;
    var start = 0;
    while (start < items.length) {
      final role = items[start].timelineRole;
      if (role == null) {
        start++;
        continue;
      }
      var firstIndex = prefix.length + start;
      var running = items[start].live;
      if (start == 0 &&
          previous != null &&
          previous.role == role &&
          previous.lastIndex == prefix.length - 1) {
        firstIndex = previous.firstIndex;
        running |= previous.running;
        retainedSpans--;
      }
      var end = start + 1;
      while (end < items.length && items[end].timelineRole == role) {
        running |= items[end].live;
        end++;
      }
      spanIndices.fillRange(start, end, retainedSpans + spans.length);
      spans.add(
        RoleSpan(
          role: role,
          firstIndex: firstIndex,
          lastIndex: prefix.length + end - 1,
          running: running,
        ),
      );
      start = end;
    }
  }
}

final class _OpenTurn {
  _OpenTurn(this.responseId, this.firstIndex)
    : lastIndex = firstIndex,
      running = false;

  _OpenTurn.resume(ConversationTurn turn)
    : responseId = turn.responseId,
      firstIndex = turn.firstIndex,
      lastIndex = turn.lastIndex,
      promptIndex = turn.promptIndex,
      replyIndex = turn.replyIndex,
      running = turn.running;

  final int responseId;
  final int firstIndex;
  int lastIndex;
  int? promptIndex;
  int? replyIndex;
  bool running;

  void add(int index, TimelineItem item) {
    running |= item.live;
    if (item.responseId != null || running) lastIndex = index;
    if (item.responseId == null || item is! MessageTimelineItem) return;
    switch (item.role) {
      case Role.user:
        promptIndex ??= index;
      case Role.assistant when item.text.trim().isNotEmpty:
        replyIndex = index;
      case Role.assistant || Role.system || Role.tool:
        break;
    }
  }

  ConversationTurn finish() {
    final first = firstIndex;
    final skipped = <int>[?promptIndex, ?replyIndex]..sort();
    return ConversationTurn(
      responseId: responseId,
      firstIndex: first,
      lastIndex: lastIndex,
      promptIndex: promptIndex,
      replyIndex: replyIndex,
      running: running,
      stepIndices: UnmodifiableListView(
        Iterable.generate(lastIndex - first + 1 - skipped.length, (offset) {
          var index = first + offset;
          for (final skip in skipped) {
            if (index >= skip) index++;
          }
          return index;
        }),
      ),
    );
  }
}
