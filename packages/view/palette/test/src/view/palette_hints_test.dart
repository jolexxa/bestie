import 'package:bestie_commands_use_case/bestie_commands_use_case.dart';
import 'package:bestie_palette_view/bestie_palette_view.dart';
import 'package:bestie_ui/bestie_ui.dart';
import 'package:command_protocol/command_protocol.dart';
import 'package:test/test.dart';

import '../helpers.dart';

void main() {
  final command = simpleCommand('a.one');

  test('the command list offers close', () {
    expect(paletteHintsFor(const CommandSessionClosed()), const [
      KeyHint('Esc', 'Close'),
    ]);
    expect(paletteHintsFor(browsing([command])), const [
      KeyHint('Esc', 'Close'),
    ]);
  });

  test('collecting offers back; running offers nothing', () {
    expect(
      paletteHintsFor(
        collecting(
          command: command,
          param: const TextParam(key: ParamKey<String>('name'), label: 'Name'),
        ),
      ),
      const [KeyHint('Esc', 'Back')],
    );
    expect(paletteHintsFor(invoking(command)), isEmpty);
  });

  test('a pane offers its own way back', () {
    expect(
      paletteHintsFor(
        paneSession([
          paneSnapshot(id: 1, pane: mockPane(backLabel: 'Back to list')),
        ]),
      ),
      const [KeyHint('Esc', 'Back to list')],
    );
  });
}
