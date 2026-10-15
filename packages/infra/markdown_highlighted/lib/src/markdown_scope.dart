import 'package:markdown_highlighted/src/theme/highlight_theme.dart';
import 'package:markdown_highlighted/src/theme/markdown_theme.dart';
import 'package:markdown_highlighted/src/theme/math_theme.dart';
import 'package:meta/meta.dart';
import 'package:nocterm/nocterm.dart';

/// The three themes a view in this package draws with: prose, code and math.
///
/// Prose and math compare by value. Code compares by identity, since the
/// highlight cache keys on the instance: hand the same one out until it
/// really changes.
@immutable
class MarkdownStyles {
  /// Creates a set of styles.
  const MarkdownStyles({
    required this.markdown,
    required this.highlight,
    required this.math,
  });

  /// What a view draws with where no scope was installed: attribute-only
  /// prose, dracula code and uncolorized math.
  static final MarkdownStyles terminal = MarkdownStyles(
    markdown: MarkdownTheme.terminal(),
    highlight: HighlightTheme.dracula,
    math: MathTheme.none,
  );

  /// Styling for everything that is not code or math.
  final MarkdownTheme markdown;

  /// Styling for fenced blocks, inline code, code views and diffs.
  final HighlightTheme highlight;

  /// Styling for display math.
  final MathTheme math;

  /// These styles with the given ones replaced.
  MarkdownStyles copyWith({
    MarkdownTheme? markdown,
    HighlightTheme? highlight,
    MathTheme? math,
  }) => MarkdownStyles(
    markdown: markdown ?? this.markdown,
    highlight: highlight ?? this.highlight,
    math: math ?? this.math,
  );

  @override
  bool operator ==(Object other) =>
      other is MarkdownStyles &&
      other.markdown == markdown &&
      identical(other.highlight, highlight) &&
      other.math == math;

  @override
  int get hashCode => Object.hash(markdown, identityHashCode(highlight), math);
}

/// Carries the [MarkdownStyles] in effect down the tree, so every view in
/// this package picks them up without its call site resolving them.
class MarkdownScope extends InheritedComponent {
  /// Provides [data] to [child].
  const MarkdownScope({
    required this.data,
    required super.child,
    super.key,
  });

  /// The styles in effect below this scope.
  final MarkdownStyles data;

  /// The styles in effect, or [MarkdownStyles.terminal] where no scope was
  /// installed, so a view built outside one still renders.
  static MarkdownStyles of(BuildContext context) =>
      context.dependOnInheritedComponentOfExactType<MarkdownScope>()?.data ??
      MarkdownStyles.terminal;

  @override
  bool updateShouldNotify(MarkdownScope oldComponent) =>
      data != oldComponent.data;
}
