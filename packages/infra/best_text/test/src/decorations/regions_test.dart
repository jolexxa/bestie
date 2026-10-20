import 'package:best_text/src/core/change_set.dart';
import 'package:best_text/src/core/span.dart';
import 'package:best_text/src/decorations/decoration.dart';
import 'package:best_text/src/decorations/detection.dart';
import 'package:best_text/src/decorations/regions.dart';
import 'package:test/test.dart';
import 'package:val_highlight/languages/all.dart';

const code =
    'package main\n\nimport "fmt"\n\nfunc main() {\n\tfmt.Println("hi")\n}\n';

void main() {
  late RegionSource regions;

  setUp(() {
    regions = RegionSource(
      detector: Detector(allLanguages),
      base: markdownLanguage,
      registry: allLanguagesRegistry(),
    );
  });

  group('RegionSource', () {
    test('opens a region over detected code and paints it as an island', () {
      const text = 'look:\n$code';
      final state = regions.open(const Span(6, text.length), text);
      expect((state as Locked).grammar, goLanguage);
      expect(regions.regions.single.grammar, goLanguage);
      final marks = regions.decorationsIn(const Span(0, text.length)).toList();
      expect(
        marks,
        contains(
          const Decoration(
            Span(6, 13),
            HighlightMark('keyword', layer: HighlightLayer.region),
          ),
        ),
      );
      expect(regions.decorationsIn(const Span(0, 6)), isEmpty);
    });

    test('opens nothing for prose or for the base grammar', () {
      const prose = 'just some words here\n';
      expect(
        regions.open(const Span(0, prose.length), prose),
        isA<Plaintext>(),
      );
      const markdown =
          '# Title\n\n- item one\n- item two\n\n**bold** and `code`\n';
      regions.open(const Span(0, markdown.length), markdown);
      expect(regions.regions, isEmpty);
    });

    test('follows change sets, re-highlights and closes when deleted', () {
      const text = 'a\n$code';
      regions.open(const Span(2, text.length), text);
      final insert = ChangeSet.of(const [Change.insert(0, 'xx')], text.length);
      final shifted = insert.apply(text);
      regions.mapThrough(insert, shifted);
      expect(regions.regions.single.span, Span(4, shifted.length));
      final inside = ChangeSet.of(const [
        Change.insert(5, 'ackage p'),
      ], shifted.length);
      final edited = inside.apply(shifted);
      regions.mapThrough(inside, edited);
      expect(regions.regions.single.source.text, edited.substring(4));
      final deleteAll = ChangeSet.of([
        Change.delete(from: 0, to: edited.length),
      ], edited.length);
      regions.mapThrough(deleteAll, '');
      expect(regions.regions, isEmpty);
    });

    test('keeps regions in text order and clears on demand', () {
      const text = '$code\nprose\n$code';
      regions
        ..open(const Span(code.length + 7, text.length), text)
        ..open(const Span(0, code.length), text);
      expect(regions.regions.map((region) => region.span.start), [
        0,
        code.length + 7,
      ]);
      regions.clear();
      expect(regions.regions, isEmpty);
    });
  });
}
