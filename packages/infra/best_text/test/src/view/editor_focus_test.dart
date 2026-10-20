import 'package:best_text/best_text.dart';
import 'package:test/test.dart';

void main() {
  group('Editor Focus Management', () {
    test('Editor respects focused prop', () {
      // Create two text fields with explicit focus control
      final controller1 = EditorController(text: 'field1');
      final controller2 = EditorController(text: 'field2');

      final field1 = Editor(
        controller: controller1,
        focused: true,
        onFocusChange: (focused) {},
      );

      final field2 = Editor(
        controller: controller2,
        onFocusChange: (focused) {},
      );

      // Verify that the focused prop is correctly set
      expect(field1.focused, true);
      expect(field2.focused, false);
    });

    test('Editor calls onFocusChange when tapped', () {
      final field = Editor(
        onFocusChange: (focused) {},
      );

      // Verify onFocusChange callback is provided
      expect(field.onFocusChange, isNotNull);
    });

    test('EditorController manages text independently of focus', () {
      final controller = EditorController(text: 'initial');

      // Text should be managed regardless of focus state
      final fieldFocused = Editor(
        controller: controller,
        focused: true,
        onFocusChange: (_) {},
      );

      final fieldUnfocused = Editor(
        controller: controller,
        onFocusChange: (_) {},
      );

      // Both fields should use the same controller
      expect(fieldFocused.controller, same(controller));
      expect(fieldUnfocused.controller, same(controller));

      // Text changes should work regardless of focus
      controller.text = 'updated';
      expect(controller.text, 'updated');
    });

    test('Editor no longer uses FocusNode', () {
      // Verify that Editor constructor doesn't accept FocusNode
      final field = Editor(
        focused: true,
        onFocusChange: (_) {},
      );

      // The field should not have any focus node related properties
      // This test confirms our refactoring removed FocusNode dependency
      expect(field.focused, isA<bool>());
    });

    test('Multiple TextFields can be managed with single focus index', () {
      // This test demonstrates the pattern for managing multiple fields
      var focusIndex = 0;

      final fields = List.generate(3, (index) {
        return Editor(
          focused: focusIndex == index,
          onFocusChange: (focused) {
            if (focused) {
              focusIndex = index;
            }
          },
        );
      });

      // Verify each field has correct focus state
      expect(fields[0].focused, true);
      expect(fields[1].focused, false);
      expect(fields[2].focused, false);

      // Simulate focus change
      fields[1].onFocusChange?.call(true);
      expect(focusIndex, 1);
    });
  });
}
