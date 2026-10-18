import 'package:bestie_chat_view/src/view/components/floating_label.dart';
import 'package:bestie_chat_view/src/view/components/timeline_turns.dart';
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

List<_Laid> _layOut(TimelineTurns turns) {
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
  final turns = TimelineTurns(_timeline.keys.toList());
  final laid = _layOut(turns);
  final total = laid.last.end;

  /// The turn a list row belongs to: none on a marker or on the blank row
  /// above a turn's first item.
  int? turnAtRow(int row) {
    final item = laid.firstWhere((item) => row >= item.start && row < item.end);
    final opensTurn = turns.turnFirstAt(item.index) == item.index;
    final betweenTurns = opensTurn && row < item.start + item.gap;
    if (betweenTurns || turns.items[item.index].speaker == null) return null;
    return turns.turnFirstAt(item.index);
  }

  FloatingLabel floatingAt(int offset, int rows) {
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
    );
  }

  test('floats exactly when a turn fills the top row past its label, '
      'with more than its label to spare below', () {
    for (var rows = 1; rows <= 12; rows++) {
      for (var offset = 0; offset <= total - rows; offset++) {
        final turn = turnAtRow(offset);
        final labelRow = turn == null
            ? null
            : laid[turn].start + laid[turn].gap - offset;
        final lastRow = turn == null
            ? null
            : laid[turns.turnLastAt(turn)].end - 1 - offset;
        final shouldFloat =
            labelRow != null && labelRow < 0 && lastRow! >= FloatingLabel.rows;
        final floating = floatingAt(offset, rows);
        final where = 'offset $offset in $rows rows';

        expect(floating is FloatingLabelShown, shouldFloat, reason: where);
        if (floating case FloatingLabelShown(
          :final turnFirst,
          :final speaker,
        )) {
          expect(turnFirst, turn, reason: where);
          expect(speaker, turns.items[turn!].speaker, reason: where);
        }
      }
    }
  });

  test('hides with nothing in view', () {
    expect(
      FloatingLabel.over(
        turns,
        first: null,
        placementOf: (_) => null,
        selectedIndex: 0,
      ),
      isA<FloatingLabelHidden>(),
    );
  });

  test('carries the turn running and the selection resting in it', () {
    final live = TimelineTurns([
      _message('ask', Role.user),
      _tool('a'),
      _message('streaming', Role.assistant, running: true),
    ]);
    FloatingLabel over({required int selected}) => FloatingLabel.over(
      live,
      first: const ItemInView(index: 2, top: -1, bottom: 8),
      placementOf: (index) => const ItemInView(index: 2, top: -1, bottom: 8),
      selectedIndex: selected,
    );

    expect(
      over(selected: 1),
      isA<FloatingLabelShown>()
          .having((label) => label.turnFirst, 'turnFirst', 1)
          .having((label) => label.running, 'running', isTrue)
          .having((label) => label.turnSelected, 'turnSelected', isTrue),
    );
    expect(
      over(selected: 0),
      isA<FloatingLabelShown>().having(
        (label) => label.turnSelected,
        'turnSelected',
        isFalse,
      ),
    );
  });
}
