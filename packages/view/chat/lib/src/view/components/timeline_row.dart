import 'package:bestie_chat_view/src/view/components/timeline_roles.dart';
import 'package:bestie_ui/bestie_ui.dart';
import 'package:conversation_protocol/conversation_protocol.dart';
import 'package:intentions/intentions.dart';
import 'package:markdown_highlighted/markdown_highlighted.dart';
import 'package:nocterm/nocterm.dart';

/// How the pointer or the selection rests on a row.
enum RowHighlight { none, hovered, selected }

/// One timeline row: its content in the chat column, and everything around
/// it.
@view
class TimelineRow extends StatelessComponent {
  const TimelineRow({
    required this.column,
    required this.role,
    required this.running,
    required this.highlight,
    this.lead,
    this.body,
    this.spanSelected = false,
    this.rimmed = false,
    this.frame,
    super.key,
  }) : assert(lead != null || body != null, 'a row needs a lead or a body');

  final ChatColumn column;

  /// The label this row opens a span with, or null when it continues one.
  final TimelineRole? role;

  final bool running;
  final RowHighlight highlight;

  /// Whether the selection rests anywhere in this row's turn, which puts the
  /// label in its chip.
  final bool spanSelected;

  /// One row of text at the content's left; a run-in label sits beside it.
  final Component? lead;

  /// A block a blank row beneath the lead, or the whole content without one.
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
    final label = role;
    final selected = highlight == RowHighlight.selected;
    final hovered = highlight == RowHighlight.hovered;
    final chipRole = frame == null ? theme.accent : theme.danger;
    final lead = this.lead;
    final body = this.body;
    final runIn = label != null && !column.hanging;
    final leadIndent = runIn && lead != null
        ? pillPadding + SpanRoleLabel.width + labelGap
        : 0;
    final furniture = _RowFurniture(
      column: column,
      label: label?.label,
      labelColor: (label ?? TimelineRole.user).ink(theme),
      labelWidth: SpanRoleLabel.width,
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
      chip: (selected || spanSelected) && label != null
          ? TextStyle(
              color: chipRole.onSolid,
              backgroundColor: chipRole.solid,
              fontWeight: FontWeight.bold,
            )
          : null,
      labelRowOwn: runIn && lead == null && !rimmed,
      rimmed: rimmed,
      frame: frame,
      child: WideBlockRoom(
        bleed: column.bleed,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (lead != null)
              Padding(
                padding: EdgeInsets.only(left: leadIndent.toDouble()),
                child: lead,
              ),
            if (lead != null && body != null) const SizedBox(height: 1),
            ?body,
          ],
        ),
      ),
    );
    if (!running) return furniture;
    return Stack(
      children: [
        furniture,
        Positioned(
          left: _RowFurniture.slotColumn(
            column,
            SpanRoleLabel.width,
          ).toDouble(),
          top: 0,
          width: 1,
          height: 1,
          child: const InlineSpinner(),
        ),
      ],
    );
  }
}

/// The ink a role's label takes.
extension SpanRoleInk on TimelineRole {
  Color ink(AppThemeData theme) => switch (this) {
    TimelineRole.user => theme.chatUser,
    TimelineRole.agent => theme.chatAssistant,
    TimelineRole.system => theme.chatSystem,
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

  /// Where the spinner sits.
  static int slotColumn(ChatColumn column, int labelWidth) => column.hanging
      ? column.labelRight - labelWidth - pillPadding - spinnerSlot
      : column.barColumn - spinnerSlot;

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

  /// Whether the label is drawn with a pad either side.
  bool get _labelPadded => _chip != null || (_rimmed && !_column.hanging);

  /// Where the label's letters start.
  int get _labelLeft => _column.hanging
      ? _column.labelRight - UnicodeWidth.stringWidth(_label!)
      : _column.contentLeft + (_labelPadded ? pillPadding : 0);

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
    if (child?.parentData case final BoxParentData childData) {
      childData.offset = _childOffset;
    }
    final childHeight = child?.size.height ?? 0;
    final rowWidth = constraints.maxWidth.isFinite
        ? constraints.maxWidth
        : _column.contentRight.toDouble();
    size = constraints.constrain(
      Size(rowWidth, childHeight + _childOffset.dy + _rimRows),
    );
  }

  @override
  bool hitTestChildren(HitTestResult result, {required Offset position}) =>
      child?.hitTest(result, position: position - _childOffset) ?? false;

  @override
  void paint(TerminalCanvas canvas, Offset offset) {
    super.paint(canvas, offset);
    final left = offset.dx + _column.barColumn;
    final span = (_column.contentRight - _column.barColumn).toDouble();

    final fill = _contentRows == 1 ? _lineFill : _blockFill;
    if (fill != null) {
      canvas.fillRect(
        Rect.fromLTWH(offset.dx, offset.dy, size.width, size.height),
        ' ',
        style: TextStyle(backgroundColor: fill),
      );
    }

    if (_bar case final bar? when _frame == null) {
      final style = TextStyle(color: bar);
      for (var y = 0; y < size.height; y++) {
        canvas.drawText(
          Offset(left, offset.dy + y),
          TimelineRow.barGlyph,
          style: style,
        );
      }
    }

    if (child case final child?) {
      child.paint(canvas, offset + _childOffset);
    }

    final label = _label;
    if (_frame case final frame?) {
      canvas.drawBox(
        Rect.fromLTWH(left, offset.dy, span + 1, size.height),
        border: BorderStyle.thick,
        style: TextStyle(color: frame),
      );
    }

    if (label == null) return;
    final chip = _chip;
    final pad = _labelPadded ? ' ' * pillPadding : '';
    canvas.drawText(
      Offset(offset.dx + _labelLeft - pad.length, offset.dy),
      '$pad$label$pad',
      style: chip ?? TextStyle(color: _labelColor, fontWeight: FontWeight.bold),
    );
  }
}
