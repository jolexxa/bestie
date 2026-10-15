import 'package:bestie_ui/bestie_ui.dart';
import 'package:nocterm/nocterm.dart';
import 'package:test/test.dart';

void main() {
  for (final theme in appThemes.values) {
    group(theme.name, () {
      double onPage(Color? color) => color!.apcaOn(theme.surfaceBase);

      test('headings step down the text brightnesses, never up', () {
        final inks = [
          for (final level in HeadingLevel.values)
            onPage(theme.heading(level).color),
        ];
        for (var level = 1; level < inks.length; level++) {
          expect(
            inks[level],
            lessThanOrEqualTo(inks[level - 1]),
            reason: HeadingLevel.values[level].name,
          );
        }
      });

      test('a rule reads at least as strongly as the level below it', () {
        expect(
          onPage(theme.headingRule(HeadingLevel.display)?.color),
          greaterThanOrEqualTo(
            onPage(theme.heading(HeadingLevel.section).color),
          ),
        );
        expect(
          onPage(theme.headingRule(HeadingLevel.section)?.color),
          greaterThanOrEqualTo(
            onPage(theme.heading(HeadingLevel.heading).color),
          ),
        );
      });

      test('tells the six levels apart by ink and attribute', () {
        expect(theme.heading(HeadingLevel.display).color, theme.text);
        expect(theme.heading(HeadingLevel.section).color, theme.textSecondary);
        expect(theme.heading(HeadingLevel.heading).color, theme.textMuted);
        expect(theme.heading(HeadingLevel.subheading).color, theme.textFaint);
        expect(theme.heading(HeadingLevel.minor).color, theme.textDisabled);
        expect(theme.heading(HeadingLevel.note).color, theme.textDisabled);

        final styles = HeadingLevel.values.map(theme.heading).toList();
        expect(
          styles.map((style) => style.fontWeight == FontWeight.bold),
          [true, true, true, true, true, false],
        );
        expect(
          styles.map((style) => style.fontStyle == FontStyle.italic),
          [false, false, false, false, true, true],
        );
        expect(
          styles.map((style) => style.decoration == TextDecoration.underline),
          [false, false, true, false, false, false],
        );
      });

      test('rules the first two levels in their own ink', () {
        expect(theme.headingRule(HeadingLevel.display)?.color, theme.text);
        expect(
          theme.headingRule(HeadingLevel.section)?.color,
          theme.textSecondary,
        );
        for (final level in HeadingLevel.values.skip(2)) {
          expect(theme.headingRule(level), isNull, reason: level.name);
        }
      });

      test('builds its markdown theme from the scale', () {
        final markdown = theme.markdown;
        expect(markdown.paragraphStyle?.color, theme.text);
        expect(markdown.boldStyle?.color, theme.accent.text);
        expect(markdown.boldStyle?.fontWeight, FontWeight.bold);
        expect(markdown.h1Style, theme.heading(HeadingLevel.display));
        expect(markdown.h1RuleStyle, theme.headingRule(HeadingLevel.display));
        expect(markdown.h2Style, theme.heading(HeadingLevel.section));
        expect(markdown.h2RuleStyle, theme.headingRule(HeadingLevel.section));
        expect(markdown.h3Style, theme.heading(HeadingLevel.heading));
        expect(markdown.h4Style, theme.heading(HeadingLevel.subheading));
        expect(markdown.h5Style, theme.heading(HeadingLevel.minor));
        expect(markdown.h6Style, theme.heading(HeadingLevel.note));
      });

      test('hands out one markdown theme instance per theme', () {
        expect(theme.markdown, same(theme.markdown));
      });
    });
  }
}
