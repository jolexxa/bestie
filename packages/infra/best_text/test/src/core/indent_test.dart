import 'package:best_text/src/core/indent.dart';
import 'package:test/test.dart';

void main() {
  group('IndentPolicy', () {
    test('is off without a unit', () {
      const off = IndentPolicy.off();
      expect(off.isOn, isFalse);
      expect(off.autoIndent, isFalse);
      expect(const IndentPolicy(unit: '  ').isOn, isTrue);
      expect(const IndentPolicy(unit: '  ').autoIndent, isTrue);
      expect(() => IndentPolicy(unit: ''), throwsA(isA<AssertionError>()));
    });

    test('reads leading whitespace', () {
      expect(IndentPolicy.leadingWhitespace('  \tx y'), '  \t');
      expect(IndentPolicy.leadingWhitespace('x'), '');
      expect(IndentPolicy.leadingWhitespace('   '), '   ');
    });

    test('measures what an outdent removes', () {
      const spaces = IndentPolicy(unit: '    ');
      expect(spaces.outdentLength('    x'), 4);
      expect(spaces.outdentLength('  x'), 2);
      expect(spaces.outdentLength('x'), 0);
      const tab = IndentPolicy(unit: '\t');
      expect(tab.outdentLength('\tx'), 1);
      expect(tab.outdentLength(' x'), 1);
      expect(tab.outdentLength('x'), 0);
    });

    test('compares by value', () {
      expect(const IndentPolicy(unit: '  '), const IndentPolicy(unit: '  '));
      expect(
        const IndentPolicy(unit: '  ').hashCode,
        const IndentPolicy(unit: '  ').hashCode,
      );
      expect(
        const IndentPolicy(unit: '  '),
        isNot(const IndentPolicy(unit: '  ', autoIndent: false)),
      );
    });
  });
}
