import 'package:bestie_palette_view/src/fuzzy.dart';
import 'package:command_protocol/command_protocol.dart';
import 'package:commands_use_case/commands_use_case.dart';
import 'package:intentions/intentions.dart';
import 'package:meta/meta.dart';

/// One command row the palette list renders: the command plus its most
/// recently observed availability and status.
@model
@immutable
final class PaletteRow {
  const PaletteRow({
    required this.command,
    required this.availability,
    this.status,
  });

  final Command command;
  final Availability availability;

  /// What the command's feature last reported; null when it has nothing to
  /// report.
  final CommandStatus? status;
}

/// Lays the listed commands out as palette rows.
extension PaletteRowsOf on List<CommandEntry> {
  /// The entries laid out group by group in contribution order, primary
  /// commands first within each group and unavailable ones last, keeping
  /// only the commands [matching] the query.
  List<PaletteRow> rows({String matching = ''}) {
    final matches = _matching(matching);
    final matched = [
      for (var index = 0; index < length; index++)
        if (matches.contains(index)) _rowOf(this[index]),
    ];
    final available = matched.where((row) => row.availability is Available);
    final unavailable = matched.where(
      (row) =>
          row.availability is Unavailable &&
          row.command.tier != CommandTier.contextual,
    );
    final groups = <String>{for (final row in matched) row.command.group};
    return [
      for (final group in groups) ...[
        ...available.where(
          (row) =>
              row.command.group == group &&
              row.command.tier == CommandTier.primary,
        ),
        ...available.where(
          (row) =>
              row.command.group == group &&
              row.command.tier != CommandTier.primary,
        ),
        ...unavailable.where((row) => row.command.group == group),
      ],
    ];
  }

  PaletteRow _rowOf(CommandEntry entry) => PaletteRow(
    command: entry.command,
    availability: entry.availability,
    status: entry.status,
  );

  /// Entry indexes [query] matches by group, title and keywords; every index
  /// when nothing is typed.
  Set<int> _matching(String query) {
    if (query.isEmpty) {
      return {for (var index = 0; index < length; index++) index};
    }
    return fuzzyRank(query, [
      for (final CommandEntry(:command) in this)
        '${command.group} ${command.title} ${command.keywords}',
    ], threshold: paletteMatchThreshold).toSet();
  }
}

/// Picks among laid-out palette rows.
extension PaletteRowPicks on List<PaletteRow> {
  /// The first row that can actually be activated, or 0 when none can.
  int get firstAvailable {
    final index = indexWhere((row) => row.availability is Available);
    return index < 0 ? 0 : index;
  }
}
