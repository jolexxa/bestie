import 'package:bestie_ui/bestie_ui.dart';
import 'package:nocterm/nocterm.dart';
import 'package:test/test.dart';

void main() {
  group('AppThemeData.syntax', () {
    for (final theme in appThemes.values) {
      test('${theme.name} draws code from its own palette', () {
        final syntax = theme.syntax;
        expect(syntax.background, theme.surfaceRaised);
        expect(syntax.fallback?.color, theme.text);
        expect(syntax.styleFor('keyword')?.color, theme.codeKeyword);
        expect(syntax.styleFor('keyword')?.fontWeight, FontWeight.bold);
        expect(syntax.styleFor('type')?.color, theme.codeType);
        expect(syntax.styleFor('number')?.color, theme.codeNumber);
        expect(syntax.styleFor('string')?.color, theme.success.text);
        expect(syntax.styleFor('function')?.color, theme.accent.text);
        expect(syntax.styleFor('type.builtin')?.color, theme.codeType);
        expect(syntax.styleFor('comment.doc')?.color, theme.textFaint);
        expect(syntax.styleFor('comment')?.color, theme.textFaint);
        expect(syntax.styleFor('comment')?.fontStyle, FontStyle.italic);
        expect(syntax.styleFor('link')?.color, theme.info.text);
        expect(syntax.styleFor('addition')?.color, theme.diffAddedSign);
        expect(syntax.styleFor('deletion')?.color, theme.diffRemovedSign);
      });
    }

    test('an unknown scope falls back to body text', () {
      expect(
        appThemeDefault.syntax.styleFor('no.such.scope')?.color,
        appThemeDefault.text,
      );
    });

    test('emphasis and strong carry no colour of their own', () {
      final syntax = appThemeDefault.syntax;
      expect(syntax.styleFor('emphasis')?.color, isNull);
      expect(syntax.styleFor('emphasis')?.fontStyle, FontStyle.italic);
      expect(syntax.styleFor('strong')?.color, isNull);
      expect(syntax.styleFor('strong')?.fontWeight, FontWeight.bold);
    });
  });
}
