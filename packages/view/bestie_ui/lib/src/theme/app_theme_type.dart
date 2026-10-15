import 'package:bestie_ui/src/theme/app_theme.dart';
import 'package:markdown_highlighted/markdown_highlighted.dart';
import 'package:nocterm/nocterm.dart';

// The markdown styling types an app needs to install a scope, so a host does
// not have to reach for `markdown_highlighted` just to theme its prose.
export 'package:markdown_highlighted/markdown_highlighted.dart'
    show HighlightTheme, HighlightThemeScope, MarkdownTheme, MarkdownThemeScope;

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

/// Type styling for an app theme: the heading scale and the markdown theme
/// built from it.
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

  /// Markdown in body ink with the headings on the scale and bold in the
  /// accent. Memoized by theme identity so a scope sees the same instance
  /// across builds.
  MarkdownTheme get markdown => _markdownThemes[this] ??= MarkdownTheme(
    paragraphStyle: TextStyle(color: text),
    boldStyle: TextStyle(color: accent.text, fontWeight: FontWeight.bold),
    h1Style: heading(HeadingLevel.display),
    h1RuleStyle: headingRule(HeadingLevel.display),
    h2Style: heading(HeadingLevel.section),
    h2RuleStyle: headingRule(HeadingLevel.section),
    h3Style: heading(HeadingLevel.heading),
    h4Style: heading(HeadingLevel.subheading),
    h5Style: heading(HeadingLevel.minor),
    h6Style: heading(HeadingLevel.note),
  );
}

final _markdownThemes = Expando<MarkdownTheme>('appThemeMarkdown');
