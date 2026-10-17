import 'package:bestie_ui/bestie_ui.dart';
import 'package:nocterm/nocterm.dart';
import 'package:test/test.dart';

const _reading = ContextReading(
  used: 48000,
  total: 262000,
  remainingPercent: 81,
);

void main() {
  group('ContextReading', () {
    test('reads as compact tokens, the bar before them', () {
      expect(_reading.numbers, '48k/262k');
      expect(_reading.numbersWidth, 8);
      expect(_reading.width, trackMin + 1 + 8);
    });

    test('compares by value', () {
      expect(
        _reading,
        const ContextReading(used: 48000, total: 262000, remainingPercent: 81),
      );
      expect(
        _reading.hashCode,
        const ContextReading(
          used: 48000,
          total: 262000,
          remainingPercent: 81,
        ).hashCode,
      );
      expect(
        _reading,
        isNot(
          const ContextReading(used: 1, total: 262000, remainingPercent: 81),
        ),
      );
    });
  });

  group('contextMeterSpans', () {
    String text(TextSpan span) {
      final buffer = StringBuffer();
      span.visitChildren((child) {
        if (child is TextSpan) buffer.write(child.text ?? '');
        return true;
      });
      return buffer.toString();
    }

    List<TextSpan> parts(TextSpan span) =>
        span.children!.whereType<TextSpan>().toList();

    test('fills the bar by what is used', () {
      final span = contextMeterSpans(_reading, appThemeDefault, showBar: true);
      expect(text(span), '━━━━━━━━━━ 48k/262k');
      expect(parts(span)[0].text, '━━');
      expect(parts(span)[0].style!.color, appThemeDefault.progressIndicator);
      expect(parts(span)[1].style!.color, appThemeDefault.progressTrack);
      expect(parts(span)[2].style!.color, appThemeDefault.textSecondary);
      expect(parts(span)[3].style!.color, appThemeDefault.textFaint);
    });

    test('leaves the bar out when asked, and empty with no window', () {
      expect(
        text(contextMeterSpans(_reading, appThemeDefault, showBar: false)),
        '48k/262k',
      );
      final empty = contextMeterSpans(
        const ContextReading(used: 0, total: 0, remainingPercent: 100),
        appThemeDefault,
        showBar: true,
      );
      expect(parts(empty)[0].text, '');
    });

    test('warns, then alarms, as the window runs out', () {
      Color? numbers(int remainingPercent) => parts(
        contextMeterSpans(
          ContextReading(
            used: 1,
            total: 2,
            remainingPercent: remainingPercent,
          ),
          appThemeDefault,
          showBar: false,
        ),
      )[0].style!.color;

      expect(numbers(20), appThemeDefault.textSecondary);
      expect(numbers(19), appThemeDefault.warning.text);
      expect(numbers(9), appThemeDefault.danger.text);
    });
  });
}
