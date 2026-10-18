import 'package:bestie_chat_view/src/view/components/chat_input_row.dart';
import 'package:bestie_ui/bestie_ui.dart';
import 'package:test/test.dart';

ChatColumn _runIn(int measure) =>
    ChatColumn(contentLeft: 0, measure: measure, hanging: false);

/// Cells `YOU` and its gap take before a run-in field.
final int _inlineLabel = ChatInputRow.label.length + labelGap;

void main() {
  group('ChatInputFit', () {
    test('narrows the field beside a mascot that fits', () {
      final fit = ChatInputFit.of(
        column: _runIn(60),
        rightEdge: 60,
        rows: 6,
        mascotWidth: 23,
      );

      expect(fit.mascot, isTrue);
      expect(fit.labelAbove, isFalse);
      expect(fit.fieldLeft, _inlineLabel);
      expect(fit.fieldWidth, 60 - _inlineLabel - mascotGap - 23);
    });

    test('lets the mascot go before the field drops below its minimum', () {
      final fit = ChatInputFit.of(
        column: _runIn(40),
        rightEdge: 40,
        rows: 6,
        mascotWidth: 23,
      );

      expect(fit.mascot, isFalse);
      expect(fit.labelAbove, isFalse);
      expect(fit.fieldWidth, 40 - _inlineLabel);
    });

    test('moves the label above before the field shrinks', () {
      final fit = ChatInputFit.of(column: _runIn(22), rightEdge: 22, rows: 3);

      expect(fit.labelAbove, isTrue);
      expect(fit.fieldLeft, 0);
      expect(fit.fieldWidth, 22);
    });

    test('keeps the label inline when the input has one row', () {
      final fit = ChatInputFit.of(column: _runIn(22), rightEdge: 22, rows: 1);

      expect(fit.labelAbove, isFalse);
      expect(fit.fieldWidth, 22 - _inlineLabel);
    });

    test('never stacks a hanging label, which sits in the margin', () {
      final fit = ChatInputFit.of(
        column: const ChatColumn(contentLeft: 12, measure: 10, hanging: true),
        rightEdge: 30,
        rows: 6,
      );

      expect(fit.labelAbove, isFalse);
      expect(fit.fieldLeft, 12);
      expect(fit.fieldWidth, 10);
    });
  });
}
