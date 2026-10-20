import 'package:best_text/best_text.dart';
import 'package:nocterm/nocterm.dart';
import 'package:test/test.dart';

void main() {
  group('Editor Selection', () {
    test('selection should be visible when using Shift+Arrow keys', () async {
      await testNocterm(
        'text selection rendering',
        (tester) async {
          final controller = EditorController(text: 'Hello World');

          await tester.pumpComponent(
            Container(
              width: 30,
              height: 5,
              decoration: BoxDecoration(border: BoxBorder.all()),
              child: Editor(
                controller: controller,
                focused: true,
                selectionColor: Colors.blue, // Explicitly set selection color
                cursorColor: Colors.green,
                style: const TextStyle(color: Colors.white),
              ),
            ),
          );

          // Move cursor to beginning
          for (var i = 0; i < 11; i++) {
            await tester.sendKey(LogicalKey.arrowLeft);
          }

          // Select "Hello" using Shift+Right
          for (var i = 0; i < 5; i++) {
            await tester.sendKeyEvent(
              const KeyboardEvent(
                logicalKey: LogicalKey.arrowRight,
                modifiers: ModifierKeys(shift: true),
              ),
            );
          }

          // Check that selection is not collapsed
          expect(controller.selection.isCollapsed, false);
          expect(controller.selection.main.start, 0);
          expect(controller.selection.main.end, 5);
        },
        debugPrintAfterPump: true,
      );
    });

    test('Ctrl+A should select all text', () async {
      await testNocterm(
        'select all functionality',
        (tester) async {
          final controller = EditorController(text: 'Test selection');

          await tester.pumpComponent(
            Container(
              width: 30,
              height: 3,
              decoration: BoxDecoration(border: BoxBorder.all()),
              child: Editor(
                controller: controller,
                focused: true,
                selectionColor: Colors.cyan,
                cursorColor: Colors.yellow,
              ),
            ),
          );

          // Select all with Ctrl+A
          await tester.sendKeyEvent(
            const KeyboardEvent(
              logicalKey: LogicalKey.keyA,
              modifiers: ModifierKeys(ctrl: true),
            ),
          );

          expect(controller.selection.main.start, 0);
          expect(controller.selection.main.end, controller.text.length);
        },
        debugPrintAfterPump: true,
      );
    });

    test('typing should replace selected text', () async {
      await testNocterm(
        'replace selection with typed text',
        (tester) async {
          final controller = EditorController(text: 'Replace this text');

          await tester.pumpComponent(
            Container(
              width: 30,
              height: 3,
              decoration: BoxDecoration(border: BoxBorder.all()),
              child: Editor(
                controller: controller,
                focused: true,
                selectionColor: Colors.magenta,
              ),
            ),
          );

          // Select "this"
          for (var i = 0; i < 5; i++) {
            await tester.sendKey(LogicalKey.arrowLeft);
          }
          for (var i = 0; i < 4; i++) {
            await tester.sendKeyEvent(
              const KeyboardEvent(
                logicalKey: LogicalKey.arrowLeft,
                modifiers: ModifierKeys(shift: true),
              ),
            );
          }

          // Type "that"
          await tester.enterText('that');

          expect(controller.text, 'Replace that text');
        },
        debugPrintAfterPump: true,
      );
    });

    test('visual selection highlighting', () async {
      await testNocterm(
        'check selection background color',
        (tester) async {
          final controller = EditorController(text: 'ABCDEFGHIJ');

          await tester.pumpComponent(
            Container(
              width: 20,
              height: 3,
              decoration: BoxDecoration(border: BoxBorder.all()),
              padding: const EdgeInsets.all(1),
              child: Editor(
                controller: controller,
                focused: true,
                selectionColor: Colors.blue,
                cursorColor: Colors.white,
                style: const TextStyle(
                  color: Colors.white,
                  backgroundColor: Colors.black,
                ),
              ),
            ),
          );

          await tester.pump();

          // Move to start and select first 5 characters
          for (var i = 0; i < 10; i++) {
            await tester.sendKey(LogicalKey.arrowLeft);
          }

          for (var i = 0; i < 5; i++) {
            await tester.sendKeyEvent(
              const KeyboardEvent(
                logicalKey: LogicalKey.arrowRight,
                modifiers: ModifierKeys(shift: true),
              ),
            );
          }
        },
        debugPrintAfterPump: true,
      );
    });
  });
}
