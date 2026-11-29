import 'package:bestie_palette_view/src/models/pane_cursor.dart';
import 'package:command_protocol/command_protocol.dart';
import 'package:commands_use_case/commands_use_case.dart';
import 'package:intentions/intentions.dart';

/// Shared mutable state for the palette state machine.
@model
final class PaletteData {
  PaletteData({required this.session});

  CommandSession session;

  String query = '';
  int selectedIndex = 0;

  String optionQuery = '';
  final Set<int> toggled = {};

  /// The chip the current choice param's listing is under.
  int chipIndex = 0;

  /// A cursor per open pane, keyed by the pane's id in the session.
  final Map<int, PaneCursor> cursors = {};

  void resetBrowse() {
    query = '';
    selectedIndex = 0;
  }

  void resetOptions() {
    optionQuery = '';
    toggled.clear();
    selectedIndex = 0;
    chipIndex = 0;
  }

  /// Where [param]'s chips leave the selection, so the remembered scope
  /// opens lit.
  int chipIndexFor(Param param) {
    if (param case ChoiceParam(:final chips, :final scope)) {
      final index = chips.indexWhere((chip) => chip.value == scope);
      if (index >= 0) return index;
    }
    return 0;
  }
}
