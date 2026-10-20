import 'package:best_text/src/core/selection.dart';
import 'package:best_text/src/core/word_rules.dart';
import 'package:test/test.dart';

void main() {
  const text = 'hello, wide 世界_1  end';

  group('WordRules', () {
    test('classifies characters', () {
      expect(WordRules.isWordCharacter('a'), isTrue);
      expect(WordRules.isWordCharacter('界'), isTrue);
      expect(WordRules.isWordCharacter('_'), isTrue);
      expect(WordRules.isWordCharacter(','), isFalse);
      expect(WordRules.isWordCharacter(' '), isFalse);
    });

    test('selects the run under an offset', () {
      expect(
        WordRules.rangeAt(text, 2),
        const SelectionRange(anchor: 0, head: 5),
      );
      expect(
        WordRules.rangeAt(text, 5),
        const SelectionRange(anchor: 5, head: 6),
      );
      expect(
        WordRules.rangeAt(text, 16),
        const SelectionRange(anchor: 16, head: 18),
      );
      expect(
        WordRules.rangeAt(text, 99),
        const SelectionRange(anchor: 18, head: 21),
      );
      expect(WordRules.rangeAt('', 0), const SelectionRange.cursor(0));
    });

    test('selects the paragraph under an offset', () {
      const lines = 'one\ntwo\n\nfour';
      expect(
        WordRules.paragraphAt(lines, 0),
        const SelectionRange(anchor: 0, head: 3),
      );
      expect(
        WordRules.paragraphAt(lines, 5),
        const SelectionRange(anchor: 4, head: 7),
      );
      expect(
        WordRules.paragraphAt(lines, 8),
        const SelectionRange(anchor: 8, head: 8),
      );
      expect(
        WordRules.paragraphAt(lines, 13),
        const SelectionRange(anchor: 9, head: 13),
      );
    });

    test('jumps backward to word starts', () {
      const rules = WordRules(WordJump.endOfWord);
      expect(rules.previousStart(text, 21), 18);
      expect(rules.previousStart(text, 18), 12);
      expect(rules.previousStart(text, 3), 0);
      expect(rules.previousStart(text, 0), 0);
    });

    test('jumps forward to the end of the word', () {
      const rules = WordRules(WordJump.endOfWord);
      expect(rules.nextStop(text, 0), 5);
      expect(rules.nextStop(text, 5), 11);
      expect(rules.nextStop(text, 12), 16);
      expect(rules.nextStop(text, 21), 21);
    });

    test('jumps forward to the start of the next word', () {
      const rules = WordRules(WordJump.startOfNextWord);
      expect(rules.nextStop(text, 0), 7);
      expect(rules.nextStop(text, 12), 18);
      expect(rules.nextStop(text, 18), 21);
    });
  });
}
