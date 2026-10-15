import 'package:bestie_ui/src/theme/app_theme.dart';
import 'package:nocterm/nocterm.dart';

/// The names views read before the semantic tokens, each mapped onto the
/// token that reproduces its old look. A view drops this the day it is
/// restyled; when nothing imports it, delete it.
extension LegacyAppThemeColors on AppThemeData {
  Color get background => surfaceBase;
  Color get onBackground => text;
  Color get surface => surfaceRaised;
  Color get onSurface => text;
  Color get surfaceAccent => surfaceSelected;
  Color get tabBarBackground => surfaceChrome;
  Color get tabUnselectedBackground => surfaceChip;
  Color get tabSelectedBorder => border;
  Color get tabUnselectedBorder => accent.border;
  Color get hover => surfaceHover;
  Color get errorHover => danger.subtle;
  Color get primaryTint => accent.subtle;
  Color get primaryTintSelected => surfaceSelected;
  Color get outline => borderSubtle;
  Color get outlineVariant => border;
  Color get scrollGrip => scrollbarGrip;
  Color get muted => textMuted;
  Color get mutedAccent => textFaint;
  Color get onMuted => surfaceBase;
  Color get highVisibility => special.text;
  Color get loading => accent.text;
  Color get primary => accent.text;
  Color get onPrimary => surfaceBase;
  Color get secondary => info.text;
  Color get onSecondary => surfaceBase;
  Color get onInfo => surfaceBase;
  Color get infoAccent => info.border;
  Color get error => danger.text;
  Color get onError => surfaceBase;
  Color get errorAccent => danger.border;
  Color get onSuccess => surfaceBase;
  Color get successAccent => success.border;
  Color get onWarning => surfaceBase;
  Color get selection => surfaceSelected;
  Color get onSelection => text;
}
