import 'package:bestie_commands_use_case/bestie_commands_use_case.dart';
import 'package:bestie_ui/bestie_ui.dart';

const paletteCloseHint = KeyHint('Esc', 'Close');
const paletteBackHint = KeyHint('Esc', 'Back');

/// What the status bar shows for the palette overlay.
List<KeyHint> paletteHintsFor(CommandSession session) => switch (session) {
  CommandSessionClosed() || CommandSessionBrowsing() => const [
    paletteCloseHint,
  ],
  CommandSessionCollecting() => const [paletteBackHint],
  CommandSessionInvoking() => const [],
  CommandSessionPane(:final panes) => [
    KeyHint('Esc', panes.last.pane.backLabel),
  ],
};
