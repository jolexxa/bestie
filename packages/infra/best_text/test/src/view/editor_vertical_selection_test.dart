import 'package:best_text/best_text.dart';
import 'package:nocterm/nocterm.dart';
import 'package:test/test.dart';

void main() {
  group('Editor Vertical Selection', () {
    test('Shift+Up/Down should extend selection in multiline fields', () async {
      await testNocterm(
        'vertical selection',
        (tester) async {
          final controller = EditorController(
            text: 'Line 1\nLine 2\nLine 3',
          );

          await tester.pumpComponent(
            Container(
              width: 30,
              height: 5,
              decoration: BoxDecoration(border: BoxBorder.all()),
              child: Editor(
                controller: controller,
                focused: true,
                maxLines: 3,
              ),
            ),
          );

          // Move cursor to middle of Line 2 (position after "Line 2")
          for (var i = 0; i < 8; i++) {
            await tester.sendKey(LogicalKey.arrowLeft);
          }

          // Select upward with Shift+Up
          await tester.sendKeyEvent(
            const KeyboardEvent(
              logicalKey: LogicalKey.arrowUp,
              modifiers: ModifierKeys(shift: true),
            ),
          );

          // Select downward with Shift+Down (should extend further)
          await tester.sendKeyEvent(
            const KeyboardEvent(
              logicalKey: LogicalKey.arrowDown,
              modifiers: ModifierKeys(shift: true),
            ),
          );
          await tester.sendKeyEvent(
            const KeyboardEvent(
              logicalKey: LogicalKey.arrowDown,
              modifiers: ModifierKeys(shift: true),
            ),
          );

          // Verify selection spans multiple lines
          expect(controller.selection.isCollapsed, false);
          expect(
            controller.selection.main.start < controller.selection.main.end,
            true,
          );

          // The selection should include text from multiple lines
          final selectedText = controller.text.substring(
            controller.selection.main.start,
            controller.selection.main.end,
          );
          expect(
            selectedText.contains('\n'),
            true,
            reason: 'Selection should span multiple lines',
          );
        },
        debugPrintAfterPump: true,
      );
    });

    test('vertical movement without shift should collapse selection', () async {
      await testNocterm(
        'collapse selection on vertical movement',
        (tester) async {
          final controller = EditorController(
            text: 'First line\nSecond line\nThird line',
          );

          await tester.pumpComponent(
            Container(
              width: 40,
              height: 5,
              decoration: BoxDecoration(border: BoxBorder.all()),
              child: Editor(
                controller: controller,
                focused: true,
                maxLines: 3,
              ),
            ),
          );

          // Select all text
          await tester.sendKeyEvent(
            const KeyboardEvent(
              logicalKey: LogicalKey.keyA,
              modifiers: ModifierKeys(ctrl: true),
            ),
          );

          expect(controller.selection.isCollapsed, false);

          // Move up without shift - should collapse selection
          await tester.sendKey(LogicalKey.arrowUp);

          expect(controller.selection.isCollapsed, true);
        },
        debugPrintAfterPump: true,
      );
    });
  });
}
