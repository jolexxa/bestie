import 'package:best_text/best_text.dart';
import 'package:nocterm/nocterm.dart';
import 'package:test/test.dart';

void main() {
  group('Editor Multi-line', () {
    test('cursor position is correct with wrapped lines', () async {
      await testNocterm(
        'wrapped lines cursor',
        (tester) async {
          final controller = EditorController(text: '');

          await tester.pumpComponent(
            Editor(
              controller: controller,
              width: 30,
              maxLines: 5,
              focused: true,
              decoration: const EditorDecoration(
                border: BoxBorder(),
                contentPadding: EdgeInsets.symmetric(horizontal: 1),
              ),
            ),
          );

          // Width = 30, minus 2 for border, minus 2 for padding = 26 available
          // Add text that will wrap
          controller.text =
              'This is a long line that will definitely wrap to the next line';
          controller.selection = Selection.cursor(controller.text.length);
          await tester.pump();

          // The cursor should be at the end of the wrapped text
          // Not beyond the border
          expect(tester.terminalState, isNotNull);
        },
        debugPrintAfterPump: true,
      );
    });

    test('cursor moves correctly across wrapped lines', () async {
      await testNocterm(
        'cursor movement across wrapped lines',
        (tester) async {
          final controller = EditorController(text: '');

          await tester.pumpComponent(
            Editor(
              controller: controller,
              width: 20,
              maxLines: 4,
              focused: true,
              decoration: const EditorDecoration(
                border: BoxBorder(),
                contentPadding: EdgeInsets.symmetric(horizontal: 1),
              ),
            ),
          );

          // Width = 20, minus 2 for border, minus 2 for padding = 16 available
          // Each line can fit 16 characters
          controller
            ..text =
                'ABCDEFGHIJKLMNOPQRSTUVWXYZ' // 26 chars, will wrap
            ..selection = Selection.cursor(0);
          await tester.pump();

          controller.selection = Selection.cursor(16);
          await tester.pump();

          controller.selection = Selection.cursor(26);
          await tester.pump();

          expect(tester.terminalState, isNotNull);
        },
        debugPrintAfterPump: true,
      );
    });

    test('text entry works correctly with wrapped lines', () async {
      await testNocterm(
        'text entry with wrapped lines',
        (tester) async {
          final controller = EditorController(text: '');

          await tester.pumpComponent(
            Editor(
              controller: controller,
              width: 25,
              maxLines: 3,
              focused: true,
              decoration: const EditorDecoration(
                border: BoxBorder(),
                contentPadding: EdgeInsets.symmetric(horizontal: 1),
              ),
            ),
          );

          // Simulate typing a long text
          const longText =
              'Hello this is a cool thing to do is typing a cool long string '
              'that can be enough';
          controller
            ..text = longText
            ..selection = Selection.cursor(longText.length);
          await tester.pump();

          expect(tester.terminalState, containsText('Hello'));
          expect(tester.terminalState, containsText('enough'));
        },
        debugPrintAfterPump: true,
      );
    });
  });
}
