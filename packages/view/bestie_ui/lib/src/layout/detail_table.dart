import 'dart:math' as math;

import 'package:bestie_ui/src/layout/drop_order.dart';
import 'package:bestie_ui/src/theme/app_theme.dart';
import 'package:intentions/intentions.dart';
import 'package:nocterm/nocterm.dart';

/// One row of a [DetailTable]: a key, its value, and an optional value color.
@model
final class DetailRowData {
  const DetailRowData(this.label, this.value, {this.color});

  /// The key, drawn muted in the key column.
  final String label;

  /// The value, wrapping under the value column.
  final String value;

  /// Overrides the value's text color.
  final Color? color;
}

/// Keys and values in two aligned columns.
@view
class DetailTable extends StatelessComponent {
  const DetailTable({required this.rows, super.key});

  /// The rows to draw, top to bottom.
  final List<DetailRowData> rows;

  /// The widest a key column grows.
  static const int keyMax = 16;

  /// Between a key and its value.
  static const int keyGap = 2;

  /// How far a value under its own key is set in.
  static const int hangingIndent = 2;

  /// The narrowest a value column gets before keys stack above values.
  static const int valueMin = 20;

  @override
  Component build(BuildContext context) {
    final theme = AppTheme.of(context);
    final keyStyle = TextStyle(color: theme.textMuted);
    final keyColumn = rows
        .map((row) => UnicodeWidth.stringWidth(row.label))
        .where((width) => width <= keyMax)
        .fold(0, math.max);
    return LayoutBuilder(
      builder: (context, constraints) {
        final columns = DropOrder<_TablePart>(
          parts: [
            DropPart(_TablePart.keys, ideal: keyColumn + keyGap),
            const DropPart(_TablePart.value, ideal: valueMin),
          ],
          steps: const [DropStep.remove(_TablePart.keys)],
        ).fit(constraints.maxWidth.floor()).shows(_TablePart.keys);
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final row in rows)
              _row(
                row,
                keyColumn,
                keyStyle,
                TextStyle(color: row.color ?? theme.text),
                columns: columns,
              ),
          ],
        );
      },
    );
  }

  Component _row(
    DetailRowData row,
    int keyColumn,
    TextStyle keyStyle,
    TextStyle valueStyle, {
    required bool columns,
  }) => columns && UnicodeWidth.stringWidth(row.label) <= keyMax
      ? Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              width: (keyColumn + keyGap).toDouble(),
              child: Text(row.label, style: keyStyle),
            ),
            Expanded(child: Text(row.value, style: valueStyle)),
          ],
        )
      : Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(row.label, style: keyStyle),
            Padding(
              padding: EdgeInsets.only(left: hangingIndent.toDouble()),
              child: Text(row.value, style: valueStyle),
            ),
          ],
        );
}

/// What a table lays side by side: the key column and the value column.
enum _TablePart { keys, value }
