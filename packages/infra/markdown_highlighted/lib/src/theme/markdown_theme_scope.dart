import 'package:markdown_highlighted/src/theme/markdown_theme.dart';
import 'package:nocterm/nocterm.dart';

/// Carries the [MarkdownTheme] in effect down the tree, so a `MarkdownView`
/// picks it up without every call site building one itself.
class MarkdownThemeScope extends InheritedComponent {
  /// Provides [data] to [child].
  const MarkdownThemeScope({
    required this.data,
    required super.child,
    super.key,
  });

  /// The markdown styling in effect below this scope.
  final MarkdownTheme data;

  /// The markdown theme in effect, or [MarkdownTheme.terminal] where no scope
  /// was installed, so a view built outside one still renders.
  static MarkdownTheme of(BuildContext context) =>
      context
          .dependOnInheritedComponentOfExactType<MarkdownThemeScope>()
          ?.data ??
      MarkdownTheme.terminal();

  @override
  bool updateShouldNotify(MarkdownThemeScope oldComponent) =>
      data != oldComponent.data;
}
