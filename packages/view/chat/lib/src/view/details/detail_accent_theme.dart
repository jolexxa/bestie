import 'package:bestie_chat_view/src/view/details/item_details.dart';
import 'package:bestie_ui/bestie_ui.dart';
import 'package:nocterm/nocterm.dart';

/// Resolves a [DetailAccent] against the theme — the single place meaning
/// becomes color, so the chat stub and details header cannot drift apart.
extension DetailAccentTheme on DetailAccent {
  Color resolve(AppThemeData theme) => switch (this) {
    DetailAccent.normal => theme.text,
    DetailAccent.muted => theme.textMuted,
    DetailAccent.error => theme.danger.text,
    DetailAccent.success => theme.success.text,
    DetailAccent.running => theme.info.text,
    DetailAccent.emphasis => theme.special.text,
  };

  /// The role this accent wears on a summary card, or null when it reads
  /// neutral.
  ThemeRole? get role => switch (this) {
    DetailAccent.error => ThemeRole.danger,
    DetailAccent.running => ThemeRole.info,
    DetailAccent.emphasis => ThemeRole.accent,
    DetailAccent.success => ThemeRole.success,
    DetailAccent.normal || DetailAccent.muted => null,
  };
}
