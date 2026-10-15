part of 'app_theme.dart';

/// The heading scale the app and the markdown renderer share, loudest first.
/// Brightness only ever decreases down the scale.
enum HeadingLevel {
  /// `#`: uppercase, bold, ruled with `━`. Pane titles and config pages.
  display,

  /// `##`: bold, ruled with `─`. Config cards and inspector sections.
  section,

  /// `###`: bold underline.
  heading,

  /// `####`: bold.
  subheading,

  /// `#####`: bold italic. Palette groups and tray headers.
  minor,

  /// `######`: italic.
  note,
}

/// The heading scale of an app theme.
extension AppThemeType on AppThemeData {
  /// A heading's ink and weight. Display's casing is the caller's: the
  /// markdown renderer uppercases its own `#` headings.
  TextStyle heading(HeadingLevel level) => switch (level) {
    HeadingLevel.display => TextStyle(
      color: text,
      fontWeight: FontWeight.bold,
    ),
    HeadingLevel.section => TextStyle(
      color: textSecondary,
      fontWeight: FontWeight.bold,
    ),
    HeadingLevel.heading => TextStyle(
      color: textMuted,
      fontWeight: FontWeight.bold,
      decoration: TextDecoration.underline,
    ),
    HeadingLevel.subheading => TextStyle(
      color: textFaint,
      fontWeight: FontWeight.bold,
    ),
    HeadingLevel.minor => TextStyle(
      color: textDisabled,
      fontWeight: FontWeight.bold,
      fontStyle: FontStyle.italic,
    ),
    HeadingLevel.note => TextStyle(
      color: textDisabled,
      fontStyle: FontStyle.italic,
    ),
  };

  /// The rule under a Display or Section heading, in the heading's own ink;
  /// null for the levels that draw none.
  TextStyle? headingRule(HeadingLevel level) => switch (level) {
    HeadingLevel.display => TextStyle(color: text),
    HeadingLevel.section => TextStyle(color: textSecondary),
    HeadingLevel.heading ||
    HeadingLevel.subheading ||
    HeadingLevel.minor ||
    HeadingLevel.note => null,
  };
}

MarkdownTheme _markdownFor(AppThemeData theme) => MarkdownTheme(
  paragraphStyle: TextStyle(color: theme.text),
  boldStyle: TextStyle(color: theme.accent.text, fontWeight: FontWeight.bold),
  h1Style: theme.heading(HeadingLevel.display),
  h1RuleStyle: theme.headingRule(HeadingLevel.display),
  h2Style: theme.heading(HeadingLevel.section),
  h2RuleStyle: theme.headingRule(HeadingLevel.section),
  h3Style: theme.heading(HeadingLevel.heading),
  h4Style: theme.heading(HeadingLevel.subheading),
  h5Style: theme.heading(HeadingLevel.minor),
  h6Style: theme.heading(HeadingLevel.note),
);
