import 'package:bestie_commands_use_case/bestie_commands_use_case.dart';
import 'package:bestie_palette_view/src/models/pane_cursor.dart';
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
  }
}
