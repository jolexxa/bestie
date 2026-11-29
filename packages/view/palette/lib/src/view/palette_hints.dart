import 'package:bestie_ui/bestie_ui.dart';
import 'package:command_protocol/command_protocol.dart';
import 'package:commands_use_case/commands_use_case.dart';

const paletteCloseHint = KeyHint('Esc', 'Close');
const paletteBackHint = KeyHint('Esc', 'Back');

/// What a confirm step asks of the keys.
const confirmHints = [KeyHint('Enter', 'Confirm'), KeyHint('Esc', 'Cancel')];

/// What the status bar shows for the palette overlay.
List<KeyHint> paletteHintsFor(CommandSession session) => switch (session) {
  CommandSessionClosed() || CommandSessionBrowsing() => const [
    paletteCloseHint,
  ],
  CommandSessionCollecting(:final param) => [
    if (param case ChoiceParam(:final chips) when chips.isNotEmpty)
      const KeyHint('Tab', 'Scope'),
    paletteBackHint,
  ],
  CommandSessionInvoking() => const [],
  CommandSessionPane(:final panes) => [
    KeyHint('Esc', panes.last.pane.backLabel),
  ],
};
