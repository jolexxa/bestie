import 'package:best_text/src/core/change_set.dart';
import 'package:test/test.dart';

import '../../support/random_edits.dart';

/// Applies [changes] one at a time, from the back, as a reference.
String applyNaively(String text, List<Change> changes) {
  final sorted = List.of(changes)..sort((a, b) => b.from.compareTo(a.from));
  var result = text;
  for (final change in sorted) {
    result = result.replaceRange(change.from, change.to, change.insert);
  }
  return result;
}

void main() {
  group('Change', () {
    test('describes insertions and deletions', () {
      expect(
        const Change.insert(2, 'x'),
        const Change(from: 2, to: 2, insert: 'x'),
      );
      expect(
        const Change.delete(from: 1, to: 3),
        const Change(from: 1, to: 3, insert: ''),
      );
      expect(
        const Change.insert(0, 'a"\n').toString(),
        r'Change(0..0 → "a\"\n")',
      );
      expect(
        const Change.insert(1, 'a').hashCode,
        const Change.insert(1, 'a').hashCode,
      );
    });
  });

  group('ChangeSet', () {
    test('empty set keeps the document', () {
      final set = ChangeSet.empty(5);
      expect(set.isEmpty, isTrue);
      expect(set.length, 5);
      expect(set.newLength, 5);
      expect(set.apply('hello'), 'hello');
      expect(set.changes, isEmpty);
      expect(ChangeSet.empty(0).apply(''), '');
      expect(ChangeSet.empty(0).isEmpty, isTrue);
    });

    test('applies sorted changes', () {
      final set = ChangeSet.of(const [
        Change.insert(0, '['),
        Change.delete(from: 1, to: 3),
        Change.insert(5, ']'),
      ], 5);
      expect(set.apply('hello'), '[hlo]');
      expect(set.length, 5);
      expect(set.newLength, 5);
      expect(set.isEmpty, isFalse);
    });

    test('applies changes given out of order', () {
      final set = ChangeSet.of(const [
        Change.insert(5, ']'),
        Change.insert(0, '['),
      ], 5);
      expect(set.apply('hello'), '[hello]');
    });

    test('merges adjacent replacements into one change', () {
      final set = ChangeSet.of(const [
        Change(from: 1, to: 2, insert: 'X'),
        Change(from: 2, to: 3, insert: 'Y'),
      ], 5);
      expect(set.changes, const [Change(from: 1, to: 3, insert: 'XY')]);
      expect(set.toString(), 'ChangeSet(Change(1..3 → "XY"))');
    });

    test('reports which ranges it touches', () {
      final set = ChangeSet.of(const [Change(from: 2, to: 4, insert: 'x')], 6);
      expect(set.touchesRange(0, 1), isFalse);
      expect(set.touchesRange(2), isTrue);
      expect(set.touchesRange(4), isTrue);
      expect(set.touchesRange(5, 6), isFalse);
      expect(ChangeSet.empty(6).touchesRange(0, 6), isFalse);
    });

    test('maps positions with a bias at an insertion', () {
      final set = ChangeSet.of(const [Change.insert(2, 'ab')], 4);
      expect(set.mapPos(2), 2);
      expect(set.mapPos(2, Bias.after), 4);
      expect(set.mapPos(1), 1);
      expect(set.mapPos(3), 5);
      expect(set.mapPos(4, Bias.after), 6);
    });

    test('maps positions inside a deletion to its edges', () {
      final set = ChangeSet.of(const [Change(from: 1, to: 4, insert: 'Z')], 6);
      expect(set.mapPos(1), 1);
      expect(set.mapPos(2), 1);
      expect(set.mapPos(2, Bias.after), 2);
      expect(set.mapPos(4), 2);
      expect(set.mapPos(4, Bias.after), 2);
      expect(set.mapPos(6), 4);
    });

    test('inverts against the original text', () {
      const text = 'hello world';
      final set = ChangeSet.of(const [
        Change(from: 0, to: 5, insert: 'bye'),
        Change.insert(11, '!'),
      ], text.length);
      final applied = set.apply(text);
      final inverse = set.invert(text);
      expect(inverse.apply(applied), text);
      expect(inverse.invert(applied), set);
    });

    test('composes with empty sets cheaply', () {
      final set = ChangeSet.of(const [Change.insert(0, 'a')], 3);
      expect(set.compose(ChangeSet.empty(4)), same(set));
      expect(ChangeSet.empty(3).compose(set), same(set));
      expect(set.map(ChangeSet.empty(3)), same(set));
    });

    test('composes two sets into one', () {
      final first = ChangeSet.of(const [Change.insert(0, 'ab')], 2);
      final second = ChangeSet.of(const [Change.delete(from: 1, to: 3)], 4);
      final composed = first.compose(second);
      expect(composed.apply('xy'), 'ay');
      expect(composed.changes, const [Change(from: 0, to: 1, insert: 'a')]);
    });

    test('orders same-position insertions when mapping', () {
      final mine = ChangeSet.of(const [Change.insert(1, 'A')], 2);
      final theirs = ChangeSet.of(const [Change.insert(1, 'B')], 2);
      expect(theirs.compose(mine.map(theirs)).apply('xy'), 'xBAy');
      expect(
        theirs.compose(mine.map(theirs, before: true)).apply('xy'),
        'xABy',
      );
    });

    test('rebases a deletion over an insertion inside it', () {
      final deletion = ChangeSet.of(const [Change.delete(from: 0, to: 4)], 4);
      final insertion = ChangeSet.of(const [Change.insert(2, 'ZZ')], 4);
      final rebased = deletion.map(insertion);
      expect(rebased.length, 6);
      expect(rebased.apply(insertion.apply('abcd')), 'ZZ');
    });

    test('equality compares sections and inserted text', () {
      final a = ChangeSet.of(const [Change.insert(1, 'x')], 3);
      final b = ChangeSet.of(const [Change.insert(1, 'x')], 3);
      final c = ChangeSet.of(const [Change.insert(1, 'y')], 3);
      final d = ChangeSet.of(const [Change.insert(2, 'x')], 3);
      expect(a, b);
      expect(a.hashCode, b.hashCode);
      expect(a, isNot(c));
      expect(a, isNot(d));
      expect(a, isNot(ChangeSet.empty(3)));
      expect(a == Object(), isFalse);
    });

    group('properties', () {
      final edits = RandomEdits(7);
      const rounds = 400;

      test('applying matches naive replacement for ordered changes', () {
        for (var round = 0; round < rounds; round++) {
          final text = edits.text();
          final changes = <Change>[];
          var position = 0;
          while (position <= text.length && changes.length < 4) {
            final change = edits.change(text.length);
            if (change.from < position) continue;
            changes.add(change);
            position = change.to + 1;
          }
          final set = ChangeSet.of(changes, text.length);
          expect(set.apply(text), applyNaively(text, changes));
          expect(set.newLength, set.apply(text).length);
          expect(ChangeSet.of(set.changes, set.length), set);
        }
      });

      test('composition applies both sets in order', () {
        for (var round = 0; round < rounds; round++) {
          final text = edits.text();
          final first = edits.changeSet(text.length);
          final middle = first.apply(text);
          final second = edits.changeSet(middle.length);
          expect(first.compose(second).apply(text), second.apply(middle));
        }
      });

      test('inversion round-trips the document and the set', () {
        for (var round = 0; round < rounds; round++) {
          final text = edits.text();
          final set = edits.changeSet(text.length);
          final applied = set.apply(text);
          final inverse = set.invert(text);
          expect(inverse.apply(applied), text);
          expect(inverse.invert(applied), set);
        }
      });

      test('mapping two concurrent sets converges', () {
        for (var round = 0; round < rounds; round++) {
          final text = edits.text();
          final mine = edits.changeSet(text.length);
          final theirs = edits.changeSet(text.length);
          final mineFirst = mine.compose(theirs.map(mine, before: true));
          final theirsFirst = theirs.compose(mine.map(theirs));
          expect(mineFirst.apply(text), theirsFirst.apply(text));
        }
      });

      test('mapped positions stay in range and in order', () {
        for (var round = 0; round < rounds; round++) {
          final text = edits.text();
          final set = edits.changeSet(text.length);
          var previous = 0;
          for (var position = 0; position <= text.length; position++) {
            for (final bias in Bias.values) {
              final mapped = set.mapPos(position, bias);
              expect(mapped, inInclusiveRange(0, set.newLength));
              expect(mapped, greaterThanOrEqualTo(previous));
            }
            previous = set.mapPos(position);
          }
        }
      });

      test('untouched text keeps its characters after mapping', () {
        for (var round = 0; round < rounds; round++) {
          final text = edits.text();
          final set = edits.changeSet(text.length);
          final applied = set.apply(text);
          for (var position = 0; position < text.length; position++) {
            if (set.touchesRange(position, position + 1)) continue;
            final mapped = set.mapPos(position);
            expect(applied[mapped], text[position]);
          }
        }
      });
    });
  });

  group('ChangeSet asserts', () {
    final set = ChangeSet.of(const [Change.insert(1, 'x')], 3);

    test('on a change outside the document', () {
      expect(
        () => ChangeSet.of(const [Change.insert(4, 'x')], 3),
        throwsA(isA<AssertionError>()),
      );
    });

    test('on applying to text of another length', () {
      expect(() => set.apply('abcd'), throwsA(isA<AssertionError>()));
    });

    test('on mapping a position outside the set', () {
      expect(() => set.mapPos(4), throwsA(isA<AssertionError>()));
    });

    test('on inverting against text of another length', () {
      expect(() => set.invert('abcd'), throwsA(isA<AssertionError>()));
    });

    test('on composing and mapping sets of other lengths', () {
      final other = ChangeSet.of(const [Change.insert(0, 'y')], 9);
      expect(() => set.compose(other), throwsA(isA<AssertionError>()));
      expect(() => set.map(other), throwsA(isA<AssertionError>()));
    });
  });
}
