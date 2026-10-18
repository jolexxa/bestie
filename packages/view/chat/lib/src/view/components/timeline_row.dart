import 'package:bestie_chat_view/src/view/components/timeline_turns.dart';
import 'package:bestie_ui/bestie_ui.dart';
import 'package:intentions/intentions.dart';
import 'package:nocterm/nocterm.dart';
// TerminalCanvas and BorderStyle aren't in nocterm's public exports.
// ignore: implementation_imports
import 'package:nocterm/src/framework/terminal_canvas.dart';

/// How the pointer or the selection rests on a row.
enum RowHighlight { none, hovered, selected }

/// One timeline row: its content in the chat column, and everything around
/// it.
@view
class TimelineRow extends StatelessComponent {
  const TimelineRow({
    required this.column,
    required this.speaker,
    required this.running,
    required this.highlight,
    this.lead,
    this.body,
    this.rimmed = false,
    this.frame,
    super.key,
  }) : assert(lead != null || body != null, 'a row needs a lead or a body');

  final ChatColumn column;

  /// The label this row opens a turn with, or null when it continues one.
  final Speaker? speaker;

  final bool running;
  final RowHighlight highlight;

  /// One row of text at the content's left; a run-in label sits beside it.
  final Component? lead;

  /// A block beneath the lead, or the whole content without one.
  final Component? body;

  /// Reserves the rows a [frame] takes, drawn or not.
  final bool rimmed;

  /// Boxes the row in this color. Needs [rimmed].
  final Color? frame;

  /// The selection bar.
  static const String barGlyph = '┃';

  @override
  Component build(BuildContext context) {
    final theme = AppTheme.of(context);
    final label = speaker;
    final selected = highlight == RowHighlight.selected;
    final hovered = highlight == RowHighlight.hovered;
    final chipRole = frame == null ? theme.accent : theme.danger;
    final lead = this.lead;
    final body = this.body;
    final runIn = label != null && !column.hanging;
    final leadIndent = runIn && lead != null
        ? Speaker.labelWidth + labelGap
        : 0;
    final furniture = _RowFurniture(
      column: column,
      label: label?.label,
      labelColor: (label ?? Speaker.user).ink(theme),
      labelWidth: Speaker.labelWidth,
      lineFill: selected
          ? theme.surfaceSelected
          : hovered
          ? theme.surfaceHover
          : null,
      blockFill: selected
          ? theme.surfaceSunken
          : hovered
          ? theme.surfaceHover
          : null,
      bar: selected
          ? theme.borderFocus
          : hovered
          ? theme.borderSubtle
          : null,
      chip: selected && label != null
          ? TextStyle(
              color: chipRole.onSolid,
              backgroundColor: chipRole.solid,
              fontWeight: FontWeight.bold,
            )
          : null,
      labelRowOwn: runIn && lead == null && !rimmed,
      rimmed: rimmed,
      frame: frame,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (lead != null)
            Padding(
              padding: EdgeInsets.only(left: leadIndent.toDouble()),
              child: lead,
            ),
          ?body,
        ],
      ),
    );
    if (!running) return furniture;
    return Stack(
      children: [
        furniture,
        Positioned(
          left: _RowFurniture.slotColumn(column, Speaker.labelWidth).toDouble(),
          top: 0,
          width: 1,
          height: 1,
          child: const InlineSpinner(),
        ),
      ],
    );
  }
}

/// The ink a speaker's label takes.
extension SpeakerInk on Speaker {
  Color ink(AppThemeData theme) => switch (this) {
    Speaker.user => theme.chatUser,
    Speaker.bestie => theme.chatAssistant,
    Speaker.system => theme.chatSystem,
  };
}

/// Lays the content out in the column and paints what surrounds it.
class _RowFurniture extends SingleChildRenderObjectComponent {
  const _RowFurniture({
    required this.column,
    required this.label,
    required this.labelColor,
    required this.labelWidth,
    required this.lineFill,
    required this.blockFill,
    required this.bar,
    required this.chip,
    required this.labelRowOwn,
    required this.rimmed,
    required this.frame,
    required Component super.child,
  });

  final ChatColumn column;
  final String? label;
  final Color labelColor;
  final int labelWidth;

  /// The fill behind one row of content, and behind more than one.
  final Color? lineFill;
  final Color? blockFill;
  final Color? bar;
  final TextStyle? chip;

  /// Whether the label takes the row above the child instead of a margin or
  /// a lead's row.
  final bool labelRowOwn;
  final bool rimmed;
  final Color? frame;

  /// Where the spinner sits: before a hanging label column, or in the bar
  /// column when labels run in at the content's edge.
  static int slotColumn(ChatColumn column, int labelWidth) => column.hanging
      ? column.labelRight - labelWidth - spinnerSlot
      : column.barColumn;

  @override
  RenderObject createRenderObject(BuildContext context) => _RenderRow(
    column: column,
    label: label,
    labelColor: labelColor,
    labelWidth: labelWidth,
    lineFill: lineFill,
    blockFill: blockFill,
    bar: bar,
    chip: chip,
    labelRowOwn: labelRowOwn,
    rimmed: rimmed,
    frame: frame,
  );

  @override
  void updateRenderObject(
    BuildContext context,
    _RenderRow renderObject,
  ) => renderObject.update(
    column: column,
    label: label,
    labelColor: labelColor,
    labelWidth: labelWidth,
    lineFill: lineFill,
    blockFill: blockFill,
    bar: bar,
    chip: chip,
    labelRowOwn: labelRowOwn,
    rimmed: rimmed,
    frame: frame,
  );
}

class _RenderRow extends RenderObject
    with RenderObjectWithChildMixin<RenderObject> {
  _RenderRow({
    required ChatColumn column,
    required String? label,
    required Color labelColor,
    required int labelWidth,
    required Color? lineFill,
    required Color? blockFill,
    required Color? bar,
    required TextStyle? chip,
    required bool labelRowOwn,
    required bool rimmed,
    required Color? frame,
  }) : _column = column,
       _label = label,
       _labelColor = labelColor,
       _labelWidth = labelWidth,
       _lineFill = lineFill,
       _blockFill = blockFill,
       _bar = bar,
       _chip = chip,
       _labelRowOwn = labelRowOwn,
       _rimmed = rimmed,
       _frame = frame;

  ChatColumn _column;
  String? _label;
  Color _labelColor;
  int _labelWidth;
  Color? _lineFill;
  Color? _blockFill;
  Color? _bar;
  TextStyle? _chip;
  bool _labelRowOwn;
  bool _rimmed;
  Color? _frame;

  /// Takes on a new look, laying out again only when the geometry moved.
  void update({
    required ChatColumn column,
    required String? label,
    required Color labelColor,
    required int labelWidth,
    required Color? lineFill,
    required Color? blockFill,
    required Color? bar,
    required TextStyle? chip,
    required bool labelRowOwn,
    required bool rimmed,
    required Color? frame,
  }) {
    final moved =
        column != _column ||
        label != _label ||
        labelWidth != _labelWidth ||
        labelRowOwn != _labelRowOwn ||
        rimmed != _rimmed;
    final recolored =
        labelColor != _labelColor ||
        lineFill != _lineFill ||
        blockFill != _blockFill ||
        bar != _bar ||
        chip != _chip ||
        frame != _frame;
    _column = column;
    _label = label;
    _labelColor = labelColor;
    _labelWidth = labelWidth;
    _lineFill = lineFill;
    _blockFill = blockFill;
    _bar = bar;
    _chip = chip;
    _labelRowOwn = labelRowOwn;
    _rimmed = rimmed;
    _frame = frame;
    if (moved) {
      markNeedsLayout();
    } else if (recolored) {
      markNeedsPaint();
    }
  }

  int get _rimRows => _rimmed ? 1 : 0;

  /// Rows the content itself takes, inside the rim and under a label row.
  int get _contentRows =>
      size.height.toInt() - 2 * _rimRows - (_labelRowOwn ? 1 : 0);

  Offset get _childOffset => Offset(
    _column.contentLeft.toDouble(),
    (_rimRows + (_labelRowOwn ? 1 : 0)).toDouble(),
  );

  /// Where the label starts; a chip's leading pad sits one cell before it.
  int get _labelLeft => _column.hanging
      ? _column.labelRight - UnicodeWidth.stringWidth(_label!)
      : _column.contentLeft;

  @override
  void setupParentData(RenderObject child) {
    if (child.parentData is! BoxParentData) {
      child.parentData = BoxParentData();
    }
  }

  @override
  void performLayout() {
    final width = _column.measure.toDouble();
    child?.layout(
      BoxConstraints(
        minWidth: width,
        maxWidth: width,
        maxHeight: constraints.maxHeight,
      ),
      parentUsesSize: true,
    );
    final childHeight = child?.size.height ?? 0;
    final rowWidth = constraints.maxWidth.isFinite
        ? constraints.maxWidth
        : _column.contentRight.toDouble();
    size = constraints.constrain(
      Size(rowWidth, childHeight + _childOffset.dy + _rimRows),
    );
  }

  @override
  void paint(TerminalCanvas canvas, Offset offset) {
    super.paint(canvas, offset);
    final left = offset.dx + _column.barColumn;
    final span = (_column.contentRight - _column.barColumn).toDouble();

    final fill = _contentRows == 1 ? _lineFill : _blockFill;
    if (fill != null) {
      canvas.fillRect(
        Rect.fromLTWH(left, offset.dy, span, size.height),
        ' ',
        style: TextStyle(backgroundColor: fill),
      );
    }

    if (child case final child?) {
      final childData = child.parentData! as BoxParentData
        ..offset = _childOffset;
      child.paint(canvas, offset + childData.offset);
    }

    final label = _label;
    if (_frame case final frame?) {
      canvas.drawBox(
        Rect.fromLTWH(left, offset.dy, span + 1, size.height),
        border: BorderStyle.thick,
        style: TextStyle(color: frame),
      );
    } else if (_bar case final bar?) {
      final style = TextStyle(color: bar);
      for (var y = 0; y < size.height; y++) {
        canvas.drawText(
          Offset(left, offset.dy + y),
          TimelineRow.barGlyph,
          style: style,
        );
      }
    }

    if (label == null) return;
    final chip = _chip;
    final labelLeft = offset.dx + _labelLeft;
    final padded = chip != null || (_rimmed && !_column.hanging);
    canvas.drawText(
      Offset(padded ? labelLeft - 1 : labelLeft, offset.dy),
      padded ? ' $label ' : label,
      style: chip ?? TextStyle(color: _labelColor, fontWeight: FontWeight.bold),
    );
  }
}
