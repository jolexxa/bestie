import 'dart:math' as math;

import 'package:bestie_chat_view/src/view/components/floating_label.dart';
import 'package:bestie_chat_view/src/view/components/timeline_roles.dart';
import 'package:bestie_ui/bestie_ui.dart';
import 'package:conversation_protocol/conversation_protocol.dart';
import 'package:test/test.dart';
import 'package:tool_protocol/tool_protocol.dart';

final _when = DateTime.utc(2026);

MessageTimelineItem _message(String id, Role role, {bool running = false}) =>
    MessageTimelineItem(
      id: id,
      role: role,
      timestamp: _when,
      blocks: const [],
      running: running,
    );

ToolActivityTimelineItem _tool(String id) => ToolActivityTimelineItem(
  id: id,
  timestamp: _when,
  stat: BlockStat(startedAt: _when, endedAt: _when),
  toolCall: const ToolCallDefault(id: 'tc', name: 'shell', arguments: {}),
);

CompactionMarkerTimelineItem _marker(String id) => CompactionMarkerTimelineItem(
  id: id,
  timestamp: _when,
  summary: 'memory',
  tokensBefore: 1000,
);

/// A timeline with a turn of every shape, and the rows each item's content
/// takes on screen.
final _timeline = <TimelineItem, int>{
  _message('one-liner', Role.user): 1,
  _message('reply', Role.assistant): 4,
  _message('two-liner', Role.user): 2,
  _tool('stack-1'): 1,
  _tool('stack-2'): 1,
  _tool('stack-3'): 1,
  _message('answer', Role.assistant): 6,
  _marker('marker'): 1,
  _message('after-marker', Role.assistant): 3,
  _message('short', Role.user): 1,
  _tool('lone-tool'): 1,
  _message('tall', Role.user): 9,
};

/// Every item laid out from the top of the list, rows from its first row.
final class _Laid {
  _Laid(this.index, this.start, this.gap, this.content);

  final int index;
  final int start;
  final int gap;
  final int content;

  int get end => start + gap + content;
}

/// What a viewport's top row shows of the turn filling it.
sealed class _TopRow {
  const _TopRow();
}

/// No turn, or a turn whose own label row is still in view.
final class _LabelInView extends _TopRow {
  const _LabelInView();
}

/// The turn opening at [turn], its label row scrolled past and its last row
/// landing at [lastRow].
final class _LabelPast extends _TopRow {
  const _LabelPast({required this.turn, required this.lastRow});

  final int turn;
  final int lastRow;
}

/// A viewport [rows] tall scrolled [offset] rows down the list.
final class _Frame {
  const _Frame({required this.offset, required this.rows, required this.top});

  final int offset;
  final int rows;
  final _TopRow top;

  @override
  String toString() => 'offset $offset in $rows rows';
}

List<_Laid> _layOut(ConversationTimeline turns) {
  final laid = <_Laid>[];
  var start = 0;
  final contentRows = _timeline.values.toList();
  for (var index = 0; index < contentRows.length; index++) {
    final gap = turns.gapAbove(index) ? 1 : 0;
    laid.add(_Laid(index, start, gap, contentRows[index]));
    start += gap + contentRows[index];
  }
  return laid;
}

void main() {
  final turns = ConversationTimeline.of(_timeline.keys.toList());
  final laid = _layOut(turns);
  final total = laid.last.end;

  /// The turn a list row belongs to: none on a marker or on the blank row
  /// above a turn's first item.
  int? turnAtRow(int row) {
    final item = laid.firstWhere((item) => row >= item.start && row < item.end);
    final span = turns.spanOf(item.index);
    if (span == null) return null;
    final opensSpan = span.firstIndex == item.index;
    final betweenSpans = opensSpan && row < item.start + item.gap;
    return betweenSpans ? null : span.firstIndex;
  }

  FloatingLabel floatingAt(int offset, int rows, {required bool hanging}) {
    ItemInView? placed(_Laid item) {
      final view = ItemInView(
        index: item.index,
        top: item.start - offset,
        bottom: item.end - offset,
      );
      return view.showsIn(rows) ? view : null;
    }

    final inView = [for (final item in laid) ?placed(item)];
    return FloatingLabel.over(
      turns,
      first: inView.first,
      placementOf: (index) => placed(laid[index]),
      selectedIndex: 0,
      hanging: hanging,
    );
  }

  int coveredAt(int offset, int rows) =>
      switch (floatingAt(offset, rows, hanging: false)) {
        FloatingLabelOverContent(rows: final covered) => covered,
        FloatingLabelInMargin() || FloatingLabelHidden() => 0,
      };

  _TopRow topRowAt(int offset) {
    final turn = turnAtRow(offset);
    if (turn == null || laid[turn].start + laid[turn].gap >= offset) {
      return const _LabelInView();
    }
    return _LabelPast(
      turn: turn,
      lastRow: laid[turns.spanOf(turn)!.lastIndex].end - 1 - offset,
    );
  }

  final frames = [
    for (var rows = 1; rows <= 12; rows++)
      for (var offset = 0; offset <= total - rows; offset++)
        _Frame(offset: offset, rows: rows, top: topRowAt(offset)),
  ];

  test(
    'over the content, floats while a turn fills the top row past its label, '
    'giving up its blank row and then itself before it would cover the last '
    'row',
    () {
      for (final frame in frames) {
        final floating = floatingAt(frame.offset, frame.rows, hanging: false);
        switch (frame.top) {
          case _LabelPast(:final turn, :final lastRow) when lastRow >= 1:
            expect(
              floating,
              isA<FloatingLabelOverContent>()
                  .having(
                    (label) => label.rows,
                    'rows',
                    math.min(FloatingLabel.fullRows, lastRow),
                  )
                  .having((label) => label.spanFirst, 'spanFirst', turn)
                  .having(
                    (label) => label.role,
                    'role',
                    turns.items[turn].timelineRole,
                  ),
              reason: '$frame',
            );
          case _LabelPast() || _LabelInView():
            expect(floating, isA<FloatingLabelHidden>(), reason: '$frame');
        }
      }
    },
  );

  test(
    'in the margin, floats while a turn fills the top row past its label, '
    'down to its last row',
    () {
      for (final frame in frames) {
        final floating = floatingAt(frame.offset, frame.rows, hanging: true);
        switch (frame.top) {
          case _LabelPast(:final turn):
            expect(
              floating,
              isA<FloatingLabelInMargin>()
                  .having((label) => label.spanFirst, 'spanFirst', turn)
                  .having(
                    (label) => label.role,
                    'role',
                    turns.items[turn].timelineRole,
                  ),
              reason: '$frame',
            );
          case _LabelInView():
            expect(floating, isA<FloatingLabelHidden>(), reason: '$frame');
        }
      }
    },
  );

  test('never uncovers a row that scrolled under it', () {
    for (final _Frame(:offset, :rows) in frames) {
      if (offset + rows >= total) continue;
      expect(
        coveredAt(offset + 1, rows),
        greaterThanOrEqualTo(coveredAt(offset, rows) - 1),
        reason: 'offset $offset to ${offset + 1} in $rows rows',
      );
    }
  });

  test('hides with nothing in view', () {
    expect(
      FloatingLabel.over(
        turns,
        first: null,
        placementOf: (_) => null,
        selectedIndex: 0,
        hanging: false,
      ),
      isA<FloatingLabelHidden>(),
    );
  });

  test('carries the turn running and the selection resting in it', () {
    final live = ConversationTimeline.of([
      _message('ask', Role.user),
      _tool('a'),
      _message('streaming', Role.assistant, running: true),
    ]);
    FloatingLabel over({required int selected, bool hanging = false}) =>
        FloatingLabel.over(
          live,
          first: const ItemInView(index: 2, top: -1, bottom: 8),
          placementOf: (index) =>
              const ItemInView(index: 2, top: -1, bottom: 8),
          selectedIndex: selected,
          hanging: hanging,
        );

    expect(
      over(selected: 1),
      isA<FloatingLabelShown>()
          .having((label) => label.spanFirst, 'spanFirst', 1)
          .having((label) => label.running, 'running', isTrue)
          .having((label) => label.spanSelected, 'spanSelected', isTrue),
    );
    expect(
      over(selected: 1, hanging: true),
      isA<FloatingLabelShown>()
          .having((label) => label.running, 'running', isTrue)
          .having((label) => label.spanSelected, 'spanSelected', isTrue),
    );
    expect(
      over(selected: 0),
      isA<FloatingLabelShown>().having(
        (label) => label.spanSelected,
        'spanSelected',
        isFalse,
      ),
    );
  });
}
