import 'package:markdown_highlighted/src/theme/highlight_theme.dart';
import 'package:nocterm/nocterm.dart';

/// Carries the [HighlightTheme] in effect down the tree, so a `MarkdownView`
/// colors its code blocks without every call site passing one.
class HighlightThemeScope extends InheritedComponent {
  /// Provides [data] to [child].
  const HighlightThemeScope({
    required this.data,
    required super.child,
    super.key,
  });

  /// The code styling in effect below this scope.
  final HighlightTheme data;

  /// The highlight theme in effect, or [HighlightTheme.dracula] where no
  /// scope was installed, so a view built outside one still colors code.
  static HighlightTheme of(BuildContext context) =>
      context
          .dependOnInheritedComponentOfExactType<HighlightThemeScope>()
          ?.data ??
      HighlightTheme.dracula;

  @override
  bool updateShouldNotify(HighlightThemeScope oldComponent) =>
      !identical(data, oldComponent.data);
}
