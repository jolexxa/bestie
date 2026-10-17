import 'package:bestie_commands_use_case/bestie_commands_use_case.dart';
import 'package:bestie_palette_view/bestie_palette_view.dart';
import 'package:logic_blocks/logic_blocks.dart';

import '../helpers.dart';

/// A started palette over [harness], with every output recorded.
final class Palette {
  Palette(this.harness) : logic = PaletteLogic(commands: harness.commands) {
    binding = logic.bind()
      ..onOutput<PaletteOutput>(outputs.add)
      ..onOutput<CursorMoved>((output) => moves.add(output.index));
    logic.start();
  }

  final SessionHarness harness;
  final PaletteLogic logic;
  late final LogicBlockBinding<PaletteState> binding;
  final List<PaletteOutput> outputs = [];
  final List<int> moves = [];

  MockCommandsUseCase get commands => harness.commands;
  PaletteState get state => logic.value;
  ViewingPaneState get pane => logic.value as ViewingPaneState;

  int get updates => outputs.whereType<PaletteStateUpdated>().length;
  int get closeRequests => outputs.whereType<CloseRequested>().length;

  /// Publishes [session] and lets the palette follow it.
  Future<void> publish(CommandSession session) async {
    harness.publish(session);
    await settle();
  }

  Future<void> dispose() async {
    binding.dispose();
    logic
      ..stop()
      ..dispose();
    await harness.close();
  }
}
