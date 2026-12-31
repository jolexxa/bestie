import 'package:spoken_text/spoken_text.dart';
import 'package:test/test.dart';

void main() {
  group('English numbers', () {
    test('speaks a bare numeric answer with a trailing period', () {
      expect(spokenText('  42.\n'), 'forty two.');
    });

    test('ordinary counts and references in a status update', () {
      expect(
        spokenText('**42** tests passed (98.5%).'),
        'forty two tests passed (ninety eight point five percent).',
      );
      expect(
        spokenText('PR #6 fixed 1,024 failures on the 21st attempt.'),
        'P R number six fixed one thousand and twenty four failures '
        'on the twenty first attempt.',
      );
    });

    test('preserves signs, significant zeros and abbreviated units', () {
      expect(
        spokenText('From -12.050 to +.75, still 0 % at 3ms.'),
        'From negative twelve point zero five zero to plus zero point '
        'seven five, still zero percent at three ms.',
      );
      expect(spokenText('Use F8 and F9.'), 'Use F eight and F nine.');
    });

    test(
      'keeps leading zeros and numbers beyond the machine integer range',
      () {
        expect(spokenText('PIN 007'), 'PIN zero zero seven');
        expect(
          spokenText('90000000000000000000'),
          'nine${' zero' * 19}',
        );
      },
    );

    test(
      'versions keep each component and decimal fractions keep each digit',
      () {
        expect(
          spokenText('Use `v1.10.2`, 1.2.3 or v1.20. Cost is 1.20.'),
          'Use version one dot ten dot two, one dot two dot three '
          'or version one dot twenty. Cost is one point two zero.',
        );
      },
    );

    test('reads monetary amounts with the right currency and precision', () {
      expect(
        spokenText(r'$1,234.50, $1.01 and $0.00'),
        'one thousand two hundred and thirty four dollars and fifty cents, '
        'one dollar and one cent and zero dollars',
      );
      expect(
        spokenText('€2.5 costs £1.02 plus £0.01.'),
        'two euros and fifty cents costs one pound and two pence plus '
        'one penny.',
      );
      expect(
        spokenText(r'$.05, $2, $0.008 and $1.42'),
        'five cents, two dollars, zero point zero zero eight dollars and '
        'one dollar and forty two cents',
      );
    });
  });

  group('Markdown prose', () {
    test('keeps natural words and punctuation across inline styles', () {
      expect(
        spokenText("  I'm **ready**, Zoë!\nAre you _sure_?  "),
        "I'm ready, Zoë! Are you sure?",
      );
      expect(spokenText('Already clear.'), 'Already clear.');
      expect(spokenText('   '), isEmpty);
    });

    test('separates headings, list items and hard line breaks', () {
      expect(
        spokenText('# Progress\n\n- **2** fixes\n- No failures!\n\nA  \nB'),
        'Progress. two fixes. No failures! A. B',
      );
      expect(
        spokenText('Title | Count\n---|---\nTests | 3'),
        'Title. Count. Tests. three',
      );
    });

    test('keeps link captions and image descriptions without reading URLs', () {
      expect(
        spokenText(
          'Read [the **guide**](https://example.org/?token=42) or '
          'see ![diagram](https://example.org/image.png).',
        ),
        'Read the guide or see diagram.',
      );
      expect(
        spokenText('Open https://example.com/path?key=98765 and try again.'),
        'Open link and try again.',
      );
    });

    test('reads paths and simple inline code, skips fenced code blocks', () {
      expect(
        spokenText('Fix `lib/some_file.dart:42` and run `dart test`.'),
        'Fix lib slash some underscore file dot dart line forty two '
        'and run dart test.',
      );
      expect(
        spokenText(r'Open `src\data\x.dart`.'),
        'Open src backslash data backslash x dot dart.',
      );
      expect(
        spokenText('Before.\n\n```dart\nprint(42);\n```\n\nAfter.'),
        'Before. After.',
      );
      expect(spokenText('~~~dart\nprint(42);\n~~~'), isEmpty);
    });
  });
}
