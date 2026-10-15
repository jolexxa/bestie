part of 'app_theme.dart';

MathTheme _mathFor(AppThemeData theme) => MathTheme(
  tagger: tagSymbols,
  slotStyles: [
    TextStyle(color: theme.accent.text),
    TextStyle(color: theme.info.text),
    TextStyle(color: theme.success.text),
    TextStyle(color: theme.special.text),
  ],
);
