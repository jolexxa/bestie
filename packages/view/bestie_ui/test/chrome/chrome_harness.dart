import 'package:bestie_ui/bestie_ui.dart';
import 'package:nocterm/nocterm.dart';

/// The chrome's surroundings: the theme and the terminal's size class.
Component chromed(Component child) => AppTheme(
  data: appThemeDefault,
  child: TuiTheme(
    data: appThemeDefault.tui,
    child: SizeClassProvider(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [child],
      ),
    ),
  ),
);
