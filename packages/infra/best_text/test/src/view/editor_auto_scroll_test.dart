import 'package:best_text/best_text.dart';
import 'package:clock/clock.dart';
import 'package:nocterm/nocterm.dart';
import 'package:test/test.dart';

import '../../support/find_render.dart';

Future<void> _drag(NoctermTester tester, int x, int y) => tester.sendMouseEvent(
  MouseEvent(
    button: MouseButton.left,
    x: x,
    y: y,
    pressed: true,
    isMotion: true,
  ),
);

/// Runs [body] under a clock that only moves when the test advances it, so
/// the scroller earns rows from pumped frames and never from real time.
Future<void> _withTicks(
  String description,
  Future<void> Function(NoctermTester tester, Future<void> Function() tick)
  body,
) async {
  var now = DateTime(2024);
  await withClock(Clock(() => now), () async {
    await testNocterm(description, (tester) async {
      Future<void> tick() async {
        now = now.add(const Duration(milliseconds: 100));
        await tester.pump();
      }

      await body(tester, tick);
    });
  });
}

EditorController _lines(int count) => EditorController(
  text: List.generate(count, (index) => 'line $index').join('\n'),
)..selection = Selection.cursor(0);

Component _box(Component child, {int rows = 1, int columns = 20}) => Align(
  alignment: Alignment.topLeft,
  child: SizedBox(
    height: rows.toDouble(),
    width: columns.toDouble(),
    child: child,
  ),
);

Component _editor(EditorController controller, {int? maxLines, int rows = 4}) =>
    _box(
      Editor(controller: controller, focused: true, maxLines: maxLines),
      rows: rows,
    );

void main() {
  group('a drag held at the edge', () {
    test('scrolls up to a viewport per frame and the head follows', () {
      return _withTicks('edge drag scrolls', (tester, tick) async {
        final controller = _lines(12);
        await tester.pumpComponent(_editor(controller, maxLines: 4));
        final render = findRenderEditor();
        await tester.press(0, 0);
        await _drag(tester, 1, 3);
        expect(render.firstRow, 0);
        await tick();
        expect(render.firstRow, 4);
        expect(controller.selection.main.anchor, 0);
        expect(render.map.offsetToCell(controller.selection.main.head).row, 7);
        await tick();
        expect(render.firstRow, 8);
        expect(
          render.map.offsetToCell(controller.selection.main.head).row,
          11,
        );
      });
    });

    test('stops at the end of the text and on release', () {
      return _withTicks('edge drag stops', (tester, tick) async {
        final controller = _lines(12);
        await tester.pumpComponent(_editor(controller, maxLines: 4));
        final render = findRenderEditor();
        await tester.press(0, 0);
        await _drag(tester, 1, 3);
        await tick();
        await tick();
        await tick();
        expect(render.firstRow, 8);
        await tester.release(1, 3);
        final head = controller.selection.main.head;
        await tick();
        await tick();
        expect(render.firstRow, 8);
        expect(controller.selection.main.head, head);
      });
    });

    test('scrolls toward the start from the top row', () {
      return _withTicks('top edge drag', (tester, tick) async {
        final controller = _lines(12);
        controller.selection = Selection.cursor(controller.text.length);
        await tester.pumpComponent(_editor(controller, maxLines: 4));
        final render = findRenderEditor();
        expect(render.firstRow, 8);
        await tester.press(1, 3);
        await _drag(tester, 1, 0);
        await tick();
        expect(render.firstRow, 4);
        expect(render.map.offsetToCell(controller.selection.main.head).row, 4);
      });
    });

    test('does nothing from the middle rows', () {
      return _withTicks('middle drag', (tester, tick) async {
        final controller = _lines(12);
        await tester.pumpComponent(_editor(controller, maxLines: 6, rows: 6));
        final render = findRenderEditor();
        await tester.press(0, 0);
        await _drag(tester, 1, 3);
        await tick();
        await tick();
        expect(render.firstRow, 0);
        expect(render.map.offsetToCell(controller.selection.main.head).row, 3);
      });
    });

    test('waits for a drag that began on the edge row to leave it', () {
      return _withTicks('armed drag', (tester, tick) async {
        final controller = _lines(12);
        await tester.pumpComponent(_editor(controller, maxLines: 4));
        final render = findRenderEditor();
        await tester.press(1, 3);
        await _drag(tester, 2, 3);
        await tick();
        await tick();
        expect(render.firstRow, 0);
        await _drag(tester, 2, 1);
        await _drag(tester, 2, 3);
        await tick();
        expect(render.firstRow, 4);
      });
    });

    test('scrolls a one-row box when the pointer is below it', () {
      return _withTicks('one-row box', (tester, tick) async {
        final controller = _lines(12);
        await tester.pumpComponent(_editor(controller, rows: 1));
        final render = findRenderEditor();
        await tester.press(0, 0);
        await _drag(tester, 1, 1);
        await tick();
        expect(render.firstRow, 1);
        expect(render.map.offsetToCell(controller.selection.main.head).row, 1);
        await tick();
        expect(render.firstRow, 2);
      });
    });

    test('scrolls a single-line editor by column past its right edge', () {
      return _withTicks('single-line drag', (tester, tick) async {
        final controller = EditorController(text: 'abcdefghijklmnopqrstuvwxyz')
          ..selection = Selection.cursor(0);
        await tester.pumpComponent(
          _box(
            Editor(controller: controller, focused: true),
            columns: 10,
          ),
        );
        final render = findRenderEditor();
        await tester.press(0, 0);
        await _drag(tester, 12, 0);
        await tick();
        expect(render.firstColumn, 5);
        expect(controller.selection.main.head, 13);
        await tick();
        await tick();
        await tick();
        expect(render.firstColumn, 18);
        expect(controller.selection.main.head, 26);
        await _drag(tester, 0, 0);
        await tick();
        expect(render.firstColumn, 13);
        expect(controller.selection.main.head, 13);
      });
    });

    test('a cancelled gesture stops the scrolling', () {
      return _withTicks('cancelled drag', (tester, tick) async {
        final controller = _lines(12);
        await tester.pumpComponent(_editor(controller, maxLines: 4));
        final render = findRenderEditor();
        await tester.press(0, 0);
        await _drag(tester, 1, 3);
        await tick();
        expect(render.firstRow, 4);
        render.annotation.onGesture!(
          const GestureCancelled(anchor: Offset.zero, position: Offset(1, 3)),
        );
        await tick();
        expect(render.firstRow, 4);
      });
    });
  });
}
