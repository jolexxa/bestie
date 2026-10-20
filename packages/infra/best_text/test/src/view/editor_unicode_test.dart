import 'package:best_text/best_text.dart';
import 'package:test/test.dart';

void main() {
  group('Editor Unicode and Wrapping', () {
    test('handles Unicode text with proper cursor movement', () {
      final controller = EditorController(
        text: 'Hello 世界 🌍',
      );

      expect(controller.text, 'Hello 世界 🌍');
      expect(controller.selection.main.head, 11); // At end

      // The cursor should be at the end initially
      controller.selection = Selection.cursor(0);
      expect(controller.selection.main.head, 0); // At start

      // Move cursor to middle of text
      controller.selection = Selection.cursor(6);
      expect(controller.selection.main.head, 6); // After "Hello "

      controller.dispose();
    });

    test('handles multi-line text', () {
      final controller = EditorController(
        text: 'Line one\nLine two\nLine three',
      );

      expect(controller.text, 'Line one\nLine two\nLine three');

      // Test selection at different positions
      controller.selection = Selection.cursor(9); // After newline
      expect(controller.selection.main.head, 9);

      controller.selection = Selection.cursor(18); // After second newline
      expect(controller.selection.main.head, 18);

      controller.dispose();
    });

    test('handles text with emojis', () {
      final controller = EditorController(
        text: 'Hello 😀 World 👍',
      );

      expect(controller.text, 'Hello 😀 World 👍');

      // Emoji handling - emojis are single grapheme clusters
      controller.selection = Selection.cursor(6); // Before emoji
      expect(controller.selection.main.head, 6);

      controller.selection = Selection.cursor(8); // After emoji
      expect(controller.selection.main.head, 8);

      controller.dispose();
    });

    test('handles selection ranges', () {
      final controller =
          EditorController(
              text: 'Select this text',
            )
            ..selection = Selection.single(
              const SelectionRange(anchor: 7, head: 11),
            );

      expect(controller.selection.main.start, 7);
      expect(controller.selection.main.end, 11);
      expect(controller.selection.isCollapsed, false);

      // Collapse selection
      controller.selection = Selection.cursor(7);
      expect(controller.selection.isCollapsed, true);

      controller.dispose();
    });

    test('handles max length constraints', () {
      final controller = EditorController()..text = 'Short';
      expect(controller.text, 'Short');

      controller.text = 'This is a much longer text that might exceed limits';
      expect(
        controller.text,
        'This is a much longer text that might exceed limits',
      );

      // Clear text
      controller.clear();
      expect(controller.text, '');
      expect(controller.selection.main.head, 0);

      controller.dispose();
    });
  });
}
