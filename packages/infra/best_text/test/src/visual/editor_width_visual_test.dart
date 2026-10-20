import 'package:best_text/best_text.dart';
import 'package:nocterm/nocterm.dart';
import 'package:test/test.dart';

void main() {
  test('visual test - Editor width with borders and padding', () async {
    await testNocterm(
      'visual width test',
      (tester) async {
        final controller = EditorController(
          text: 'Hello World! This is a long text that should scroll.',
        );

        await tester.pumpComponent(
          Column(
            children: [
              const Text('Editor with width=30, border, padding:'),
              const SizedBox(height: 1),
              Editor(
                controller: controller,
                width: 30,
                focused: true,
                decoration: const EditorDecoration(
                  border: BoxBorder(),
                  contentPadding: EdgeInsets.symmetric(horizontal: 1),
                ),
              ),
              const SizedBox(height: 2),
              const Text('Available width = 30 - 2(border) - 2(padding) = 26'),
              const SizedBox(height: 1),
              const Text('Test with emoji:'),
              const SizedBox(height: 1),
              Editor(
                controller: EditorController(text: 'Hi 😀👋 World 🌍🎉'),
                width: 20,
                decoration: const EditorDecoration(
                  border: BoxBorder(),
                  contentPadding: EdgeInsets.symmetric(horizontal: 1),
                ),
              ),
            ],
          ),
        );

        // Move cursor to end to test scrolling
        controller.selection = Selection.cursor(controller.text.length);
        await tester.pump();
      },
      debugPrintAfterPump: true,
    );
  });
}
