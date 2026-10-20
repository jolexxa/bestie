import 'package:best_text/best_text.dart';
import 'package:nocterm/nocterm.dart';
import 'package:test/test.dart';

void main() {
  group('Editor Cursor Styles', () {
    test('visual development - all cursor styles', () async {
      await testNocterm(
        'cursor styles visual test',
        (tester) async {
          // Create a column with different cursor styles
          await tester.pumpComponent(
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Editor Cursor Styles Demo',
                  style: TextStyle(
                    fontWeight: FontWeight.bold,
                    color: Colors.cyan,
                  ),
                ),
                const SizedBox(height: 2),

                // Block cursor (default)
                const Text(
                  'Block Cursor (default):',
                  style: TextStyle(color: Colors.yellow),
                ),
                Editor(
                  controller: EditorController(text: 'Block cursor'),
                  focused: true,
                  cursorColor: Colors.white,
                  width: 30,
                  decoration: EditorDecoration(
                    border: BoxBorder.all(color: Colors.gray),
                    focusedBorder: BoxBorder.all(color: Colors.green),
                  ),
                ),
                const SizedBox(height: 2),

                // Underline cursor
                const Text(
                  'Underline Cursor:',
                  style: TextStyle(color: Colors.yellow),
                ),
                Editor(
                  controller: EditorController(text: 'Underline cursor'),
                  cursorShape: CursorShape.underline,
                  cursorColor: Colors.cyan,
                  width: 30,
                  decoration: EditorDecoration(
                    border: BoxBorder.all(color: Colors.gray),
                  ),
                ),
                const SizedBox(height: 2),

                // Block outline cursor
                const Text(
                  'Block Outline Cursor:',
                  style: TextStyle(color: Colors.yellow),
                ),
                Editor(
                  controller: EditorController(text: 'Block outline'),
                  cursorShape: CursorShape.blockOutline,
                  cursorColor: Colors.red,
                  width: 30,
                  decoration: EditorDecoration(
                    border: BoxBorder.all(color: Colors.gray),
                  ),
                ),
              ],
            ),
          );
        },
        debugPrintAfterPump: true, // Enable visual output during development
      );
    });

    test('cursor renders correctly at different positions', () async {
      await testNocterm(
        'cursor position test',
        (tester) async {
          final controller = EditorController(text: 'Hello World')
            ..selection = Selection.cursor(0);
          await tester.pumpComponent(
            Editor(
              controller: controller,
              focused: true,
              cursorShape: CursorShape.underline,
              width: 20,
            ),
          );

          expect(tester.terminalState, isNotNull);

          // Test cursor at middle
          controller.selection = Selection.cursor(5);
          await tester.pumpComponent(
            Editor(
              controller: controller,
              focused: true,
              cursorShape: CursorShape.underline,
              width: 20,
            ),
          );

          expect(tester.terminalState, isNotNull);

          // Test cursor at end
          controller.selection = Selection.cursor(controller.text.length);
          await tester.pumpComponent(
            Editor(
              controller: controller,
              focused: true,
              cursorShape: CursorShape.underline,
              width: 20,
            ),
          );

          expect(tester.terminalState, isNotNull);
        },
        debugPrintAfterPump: true,
      );
    });

    test('empty field shows cursor correctly', () async {
      await testNocterm(
        'empty field cursor test',
        (tester) async {
          await tester.pumpComponent(
            const Column(
              children: [
                Text('Empty fields with different cursor styles:'),
                SizedBox(height: 1),
                Editor(
                  focused: true,
                  placeholder: 'Block cursor...',
                  width: 25,
                ),
                Editor(
                  cursorShape: CursorShape.underline,
                  placeholder: 'Underline cursor...',
                  width: 25,
                ),
                Editor(
                  cursorShape: CursorShape.blockOutline,
                  placeholder: 'Outline cursor...',
                  width: 25,
                ),
              ],
            ),
          );
        },
        debugPrintAfterPump: true,
      );
    });

    test('cursor style changes dynamically', () async {
      await testNocterm(
        'dynamic cursor style test',
        (tester) async {
          final controller = EditorController(text: 'Dynamic cursor');

          // Start with block cursor
          await tester.pumpComponent(
            Editor(
              controller: controller,
              focused: true,
              width: 20,
            ),
          );

          // Change to underline cursor
          await tester.pumpComponent(
            Editor(
              controller: controller,
              focused: true,
              cursorShape: CursorShape.underline,
              width: 20,
            ),
          );
        },
        debugPrintAfterPump: true,
      );
    });

    test('non-blinking cursor', () async {
      await testNocterm(
        'non-blinking cursor test',
        (tester) async {
          await tester.pumpComponent(
            Column(
              children: [
                const Text(
                  'Non-blinking cursors:',
                  style: TextStyle(fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 1),
                const Text('Static block cursor:'),
                Editor(
                  controller: EditorController(text: 'No blinking'),
                  focused: true,
                  width: 25,
                  decoration: EditorDecoration(
                    border: BoxBorder.all(color: Colors.gray),
                    focusedBorder: BoxBorder.all(color: Colors.green),
                  ),
                ),
                const SizedBox(height: 1),
                const Text('Fast blinking cursor (400ms):'),
                Editor(
                  controller: EditorController(text: 'Fast blink'),
                  cursorShape: CursorShape.underline,
                  cursorBlinkRate: const Duration(milliseconds: 400),
                  width: 25,
                  decoration: EditorDecoration(
                    border: BoxBorder.all(color: Colors.gray),
                  ),
                ),
                const SizedBox(height: 1),
                const Text('Slow blinking cursor (1500ms):'),
                Editor(
                  controller: EditorController(text: 'Slow blink'),
                  cursorBlinkRate: const Duration(milliseconds: 1500),
                  width: 25,
                  decoration: EditorDecoration(
                    border: BoxBorder.all(color: Colors.gray),
                  ),
                ),
              ],
            ),
          );
        },
        debugPrintAfterPump: true,
      );
    });
  });
}
