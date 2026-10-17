import 'package:bestie_ui/bestie_ui.dart';

/// Esc, which closes the config overlay.
const KeyHint configCloseHint = KeyHint('Esc', 'Close');

/// Tab, which moves to the next page.
const KeyHint configPagesHint = KeyHint('Tab', 'Pages');

/// Esc while typing a value, which abandons it.
const KeyHint configCancelHint = KeyHint('Esc', 'Cancel');

/// Ctrl+N while typing a value, which inserts a line break.
const KeyHint configNewlineHint = KeyHint('Ctrl+N', 'Newline');

/// What the status bar shows for the config overlay.
List<KeyHint> configHintsFor({required bool editing}) => editing
    ? const [configCancelHint, configNewlineHint]
    : const [configCloseHint, configPagesHint];
