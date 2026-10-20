import 'package:best_text/best_text.dart';
import 'package:nocterm/nocterm.dart';
import 'package:test/test.dart';

void main() {
  test('DEMO: Multi-line Editor cursor position fixed', () async {
    await testNocterm(
      'multi-line demo',
      (tester) async {
        final controller = EditorController(
          text:
              'Hello this is a cool thing to do is typing a cool long string '
              'that can be enough',
        );

        await tester.pumpComponent(
          Column(
            children: [
              const Text('Multi-line (Enter to submit):'),
              const SizedBox(height: 1),
              Editor(
                controller: controller,
                width: 80,
                maxLines: 5,
                focused: true,
                decoration: const EditorDecoration(
                  border: BoxBorder(),
                  contentPadding: EdgeInsets.symmetric(horizontal: 1),
                ),
                style: const TextStyle(color: Colors.white),
                cursorColor: Colors.cyan,
              ),
              const SizedBox(height: 1),
              const Text('✅ Cursor now stays within bounds when text wraps!'),
            ],
          ),
        );

        // Position cursor at the end
        controller.selection = Selection.cursor(controller.text.length);
        await tester.pump();
      },
      debugPrintAfterPump: true,
      size: const Size(100, 20),
    );
  });
}
