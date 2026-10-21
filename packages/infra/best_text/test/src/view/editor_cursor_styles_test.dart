import 'package:best_text/best_text.dart';
import 'package:nocterm/nocterm.dart';
import 'package:test/test.dart';

void main() {
  group('the terminal cursor', () {
    test('sits at the head in the given shape', () async {
      await testNocterm('cursor shape', (tester) async {
        final controller = EditorController(text: 'Hello')
          ..selection = Selection.cursor(2);
        await tester.pumpComponent(
          Editor(
            controller: controller,
            focused: true,
            cursorShape: CursorShape.underline,
            width: 20,
          ),
        );
        expect(
          tester.cursor,
          const TerminalCursor(x: 2, y: 0, shape: CursorShape.underline),
        );
        controller.selection = Selection.cursor(5);
        await tester.pump();
        expect(tester.cursor?.x, 5);
      });
    });

    test('is a block by default', () async {
      await testNocterm('cursor default', (tester) async {
        await tester.pumpComponent(
          Editor(controller: EditorController(text: 'a'), focused: true),
        );
        expect(tester.cursor?.shape, CursorShape.block);
      });
    });

    test('is hidden while unfocused or switched off', () async {
      await testNocterm('cursor hidden', (tester) async {
        final controller = EditorController(text: 'a');
        await tester.pumpComponent(Editor(controller: controller));
        expect(tester.cursor, isNull);
        await tester.pumpComponent(
          Editor(controller: controller, focused: true, showCursor: false),
        );
        expect(tester.cursor, isNull);
      });
    });

    test('is hidden while scrolled out of the viewport', () async {
      await testNocterm('cursor scrolled', (tester) async {
        final controller = EditorController(text: 'a\nb\nc\nd\ne\nf')
          ..selection = Selection.cursor(0);
        await tester.pumpComponent(
          Editor(controller: controller, focused: true, maxLines: 2),
        );
        expect(tester.cursor?.y, 0);
        await tester.sendMouseEvent(
          const MouseEvent(
            button: MouseButton.wheelDown,
            x: 0,
            y: 0,
            pressed: true,
          ),
        );
        expect(tester.cursor, isNull);
        controller.selection = Selection.cursor(2);
        await tester.pump();
        expect(tester.cursor?.y, 0, reason: 'the viewport follows the head');
      });
    });

    test('counts consecutive newlines once', () async {
      await testNocterm('cursor rows', (tester) async {
        final controller = EditorController(text: 'a\n\nb\nc')
          ..selection = Selection.cursor(0);
        await tester.pumpComponent(
          Editor(controller: controller, width: 20, maxLines: 6, focused: true),
        );
        final atA = tester.cursor!;
        controller.selection = Selection.cursor(3);
        await tester.pump();
        final atB = tester.cursor!;
        controller.selection = Selection.cursor(5);
        await tester.pump();
        final atC = tester.cursor!;
        expect(atB.y - atA.y, 2);
        expect(atC.y - atA.y, 3);
        expect(atB.x, atA.x);
      });
    });

    test('sits on the placeholder while the text is empty', () async {
      await testNocterm('cursor placeholder', (tester) async {
        await tester.pumpComponent(
          Editor(
            controller: EditorController(),
            focused: true,
            placeholder: 'type here',
          ),
        );
        expect(tester.cursor, const TerminalCursor(x: 0, y: 0));
      });
    });
  });
}
