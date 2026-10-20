import 'package:best_text/src/core/change_set.dart';
import 'package:best_text/src/core/history.dart';
import 'package:best_text/src/core/selection.dart';
import 'package:best_text/src/core/span.dart';
import 'package:best_text/src/decorations/decoration.dart';
import 'package:best_text/src/decorations/token_state.dart';
import 'package:test/test.dart';

const keyword = HighlightMark('keyword');
const island = HighlightMark('string', layer: HighlightLayer.region);
const chip = TokenMark(Chip());
const selected = SelectionMark();
const remote = RemoteMark(Actor('ai'));

void main() {
  group('DecorationKind', () {
    test('ranks selection over chips over regions over the base', () {
      expect(keyword.priority, lessThan(island.priority));
      expect(island.priority, lessThan(chip.priority));
      expect(chip.priority, lessThan(remote.priority));
      expect(remote.priority, lessThan(selected.priority));
    });

    test('compares by value', () {
      expect(keyword, const HighlightMark('keyword'));
      expect(keyword.hashCode, const HighlightMark('keyword').hashCode);
      expect(keyword, isNot(island));
      expect(keyword.toString(), 'HighlightMark(keyword, base)');
      expect(chip, const TokenMark(Chip()));
      expect(chip.hashCode, const TokenMark(Chip()).hashCode);
      expect(chip, isNot(const TokenMark(Draft())));
      expect(chip.toString(), 'TokenMark(Chip())');
      expect(selected, const SelectionMark());
      expect(selected.hashCode, const SelectionMark().hashCode);
      expect(selected.toString(), 'SelectionMark()');
      expect(remote, const RemoteMark(Actor('ai')));
      expect(remote.hashCode, const RemoteMark(Actor('ai')).hashCode);
      expect(remote, isNot(const RemoteMark(Actor('other'))));
      expect(remote.toString(), 'RemoteMark(Actor(ai))');
    });
  });

  group('Decoration', () {
    test('shifts and compares by value', () {
      const decoration = Decoration(Span(1, 3), keyword);
      expect(decoration.shift(2), const Decoration(Span(3, 5), keyword));
      expect(decoration, const Decoration(Span(1, 3), keyword));
      expect(
        decoration.hashCode,
        const Decoration(Span(1, 3), keyword).hashCode,
      );
      expect(decoration, isNot(const Decoration(Span(1, 3), chip)));
      expect(
        decoration.toString(),
        'Decoration(Span(1, 3), HighlightMark(keyword, base))',
      );
    });
  });

  group('DecorationRun', () {
    test('compares by span and kinds in order', () {
      const run = DecorationRun(Span(0, 2), [keyword, chip]);
      expect(run, const DecorationRun(Span(0, 2), [keyword, chip]));
      expect(
        run.hashCode,
        const DecorationRun(Span(0, 2), [keyword, chip]).hashCode,
      );
      expect(run, isNot(const DecorationRun(Span(0, 2), [chip, keyword])));
      expect(run, isNot(const DecorationRun(Span(0, 2), [keyword])));
      expect(run.toString(), startsWith('DecorationRun(Span(0, 2), ['));
    });
  });

  group('mergeDecorations', () {
    test('splits overlaps into runs ordered by priority', () {
      final runs = mergeDecorations(
        const [
          Decoration(Span(0, 6), keyword),
          Decoration(Span(4, 8), selected),
          Decoration(Span(2, 4), chip),
        ],
        const Span(0, 10),
      );
      expect(runs, const [
        DecorationRun(Span(0, 2), [keyword]),
        DecorationRun(Span(2, 4), [keyword, chip]),
        DecorationRun(Span(4, 6), [keyword, selected]),
        DecorationRun(Span(6, 8), [selected]),
      ]);
    });

    test('clips to the window and drops what falls outside', () {
      final runs = mergeDecorations(
        const [
          Decoration(Span(0, 6), keyword),
          Decoration(Span(8, 9), chip),
          Decoration(Span(3, 3), selected),
        ],
        const Span(2, 7),
      );
      expect(runs, const [
        DecorationRun(Span(2, 6), [keyword]),
      ]);
    });

    test('yields nothing for nothing', () {
      expect(mergeDecorations(const [], const Span(0, 5)), isEmpty);
    });
  });

  group('mapDecorations', () {
    test('moves spans through a change set and drops collapsed ones', () {
      final changes = ChangeSet.of(
        const [Change.insert(0, 'ab'), Change.delete(from: 4, to: 6)],
        8,
      );
      final mapped = mapDecorations(
        const [Decoration(Span(1, 3), keyword), Decoration(Span(4, 6), chip)],
        changes,
      );
      expect(mapped, const [Decoration(Span(3, 5), keyword)]);
    });
  });

  group('sources', () {
    test('compose concatenates and the empty source yields nothing', () {
      Iterable<Decoration> one(Span span) => const [
        Decoration(Span(0, 1), keyword),
      ];
      Iterable<Decoration> two(Span span) => const [
        Decoration(Span(1, 2), chip),
      ];
      final composed = composeSources([one, noDecorations, two]);
      expect(composed(const Span(0, 2)).toList(), const [
        Decoration(Span(0, 1), keyword),
        Decoration(Span(1, 2), chip),
      ]);
    });

    test('the selection source marks non-empty ranges in the window', () {
      final source = selectionSource(
        Selection(
          ranges: const [
            SelectionRange(anchor: 5, head: 2),
            SelectionRange.cursor(7),
            SelectionRange(anchor: 20, head: 25),
          ],
        ),
      );
      expect(source(const Span(0, 10)).toList(), const [
        Decoration(Span(2, 5), selected),
      ]);
    });
  });
}
