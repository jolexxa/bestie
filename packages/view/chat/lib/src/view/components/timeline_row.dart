import 'package:bestie_chat_view/src/view/components/timeline_turns.dart';
import 'package:bestie_ui/bestie_ui.dart';
import 'package:intentions/intentions.dart';
import 'package:nocterm/nocterm.dart';
// TerminalCanvas and BorderStyle aren't in nocterm's public exports.
// ignore: implementation_imports
import 'package:nocterm/src/framework/terminal_canvas.dart';

/// How the pointer or the selection rests on a row.
enum RowHighlight { none, hovered, selected }

/// One timeline row: the content in the chat column, and everything around
/// it. A [speaker] label hangs in the left margin or runs in; the spinner
/// slot before it lights while [running]; the selection bar, the fill and
/// the label's chip follow [highlight]; a [rimmed] row reserves a rule row
/// above and below so that boxing it in [frame] never moves the list.
///
/// A hanging label ends where the bar column starts, so on a label's row the
/// bar gives way: a selected row's chip caps it, a hovered row's fill carries
/// it, and a framed row's chip takes the box's corner. A run-in label starts
/// at the content's edge and the spinner takes the bar column beside it.
@view
class TimelineRow extends StatelessComponent {
  const TimelineRow({
    required this.column,
    required this.speaker,
    required this.running,
    required this.highlight,
    required this.oneLine,
    required this.child,
    this.rimmed = false,
    this.frame,
    super.key,
  });

  final ChatColumn column;

  /// The label this row opens a turn with, or null when it continues one.
  final Speaker? speaker;

  final bool running;
  final RowHighlight highlight;

  /// A single row takes the selected fill; a block takes the sunken one.
  final bool oneLine;

  /// Reserves the rows a [frame] takes, drawn or not.
  final bool rimmed;

  /// Boxes the row in this color. Needs [rimmed].
  final Color? frame;

  final Component child;

  /// The selection bar.
  static const String barGlyph = '┃';

  @override
  Component build(BuildContext context) {
    final theme = AppTheme.of(context);
    final label = speaker;
    final selected = highlight == RowHighlight.selected;
    final hovered = highlight == RowHighlight.hovered;
    final chipRole = frame == null ? theme.accent : theme.danger;
    final furniture = _RowFurniture(
      column: column,
      label: label?.label,
      labelColor: (label ?? Speaker.user).ink(theme),
      labelWidth: Speaker.labelWidth,
      fill: selected
          ? (oneLine ? theme.surfaceSelected : theme.surfaceSunken)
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
      oneLine: oneLine,
      rimmed: rimmed,
      frame: frame,
      child: child,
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
    required this.fill,
    required this.bar,
    required this.chip,
    required this.oneLine,
    required this.rimmed,
    required this.frame,
    required Component super.child,
  });

  final ChatColumn column;
  final String? label;
  final Color labelColor;
  final int labelWidth;
  final Color? fill;
  final Color? bar;
  final TextStyle? chip;
  final bool oneLine;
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
    fill: fill,
    bar: bar,
    chip: chip,
    oneLine: oneLine,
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
    fill: fill,
    bar: bar,
    chip: chip,
    oneLine: oneLine,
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
    required Color? fill,
    required Color? bar,
    required TextStyle? chip,
    required bool oneLine,
    required bool rimmed,
    required Color? frame,
  }) : _column = column,
       _label = label,
       _labelColor = labelColor,
       _labelWidth = labelWidth,
       _fill = fill,
       _bar = bar,
       _chip = chip,
       _oneLine = oneLine,
       _rimmed = rimmed,
       _frame = frame;

  ChatColumn _column;
  String? _label;
  Color _labelColor;
  int _labelWidth;
  Color? _fill;
  Color? _bar;
  TextStyle? _chip;
  bool _oneLine;
  bool _rimmed;
  Color? _frame;

  /// Takes on a new look, laying out again only when the geometry moved.
  void update({
    required ChatColumn column,
    required String? label,
    required Color labelColor,
    required int labelWidth,
    required Color? fill,
    required Color? bar,
    required TextStyle? chip,
    required bool oneLine,
    required bool rimmed,
    required Color? frame,
  }) {
    final moved =
        column != _column ||
        label != _label ||
        labelWidth != _labelWidth ||
        oneLine != _oneLine ||
        rimmed != _rimmed;
    final recolored =
        labelColor != _labelColor ||
        fill != _fill ||
        bar != _bar ||
        chip != _chip ||
        frame != _frame;
    _column = column;
    _label = label;
    _labelColor = labelColor;
    _labelWidth = labelWidth;
    _fill = fill;
    _bar = bar;
    _chip = chip;
    _oneLine = oneLine;
    _rimmed = rimmed;
    _frame = frame;
    if (moved) {
      markNeedsLayout();
    } else if (recolored) {
      markNeedsPaint();
    }
  }

  int get _rimRows => _rimmed ? 1 : 0;

  /// A run-in label above a block takes a row of its own; set into a rule it
  /// does not.
  bool get _labelRowOwn =>
      _label != null && !_column.hanging && !_oneLine && !_rimmed;

  /// A run-in label beside a single row pushes that row along.
  int get _runInIndent => _label != null && !_column.hanging && _oneLine
      ? _labelWidth + labelGap
      : 0;

  Offset get _childOffset => Offset(
    (_column.contentLeft + _runInIndent).toDouble(),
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
    final width = (_column.measure - _runInIndent)
        .clamp(0, _column.measure)
        .toDouble();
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

    if (_fill case final fill?) {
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
    final labelled = label != null && _column.hanging;
    if (_frame case final frame?) {
      canvas.drawBox(
        Rect.fromLTWH(left, offset.dy, span + 1, size.height),
        border: BorderStyle.thick,
        style: TextStyle(color: frame),
      );
    } else if (_bar case final bar?) {
      final style = TextStyle(color: bar);
      for (var y = labelled ? 1 : 0; y < size.height; y++) {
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
