import 'package:bestie_ui/bestie_ui.dart';
import 'package:nocterm/nocterm.dart';

/// [child] under the default app theme, as the app draws it.
Component themed(Component child) => TuiTheme(
  data: appThemeDefault.tui,
  child: AppTheme(data: appThemeDefault, child: child),
);
