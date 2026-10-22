import 'dart:math' as math;

import 'package:best_text/src/core/change_set.dart';
import 'package:best_text/src/core/editor_cell.dart';
import 'package:best_text/src/core/span.dart';
import 'package:best_text/src/decorations/decoration.dart';
import 'package:best_text/src/display/display_map.dart';
import 'package:best_text/src/intent/gestures.dart';
import 'package:best_text/src/view/editor_snapshot.dart';
import 'package:characters/characters.dart';
import 'package:clock/clock.dart';
import 'package:nocterm/nocterm.dart';

/// Lays the text out, scrolls it, paints it and turns mouse events into
/// click events.
///
/// Rows scroll through [scroll] when the editor is multiline; a single-line
/// editor scrolls by column instead. The cursor is kept in view whenever
/// the selection or the text changes.
final class RenderEditor extends RenderObject
    with MouseTrackerAnnotationProvider, ScrollableRenderObjectMixin {
  /// Draws [snapshot], scrolling rows with [scroll] and reporting clicks
  /// to [onClick], stamped with the time from [clock].
  RenderEditor({
    required EditorSnapshot snapshot,
    required ScrollController scroll,
    required this.onClick,
    Clock? clock,
  }) : _snapshot = snapshot,
       _scroll = scroll,
       _clock = clock ?? const Clock(),
       _map = DisplayMap(widthOf: UnicodeWidth.graphemeWidth) {
    _scroll
      ..attach(this)
      ..addListener(markNeedsPaint);
    _annotation = MouseTrackerAnnotation(
      dragPolicy: DragPolicy.capture,
      onGesture: _handleGesture,
      renderObject: this,
    );
  }

  /// How many rows one wheel notch scrolls.
  static const wheelRows = 3;

  /// Receives what the mouse did, in editor cells.
  final void Function(ClickEvent event) onClick;

  final Clock _clock;
  late final Stopwatch _dragTime = _clock.stopwatch()..start();
  late final EdgeAutoScroller _autoScroll = EdgeAutoScroller(
    clock: () => _dragTime.elapsed,
  );
  final DisplayMap _map;
  EditorSnapshot _snapshot;
  ScrollController _scroll;
  ChangeSet? _pendingChanges;
  var _mapIsCurrent = false;
  var _revealPending = true;
  var _firstColumn = 0;
  Offset? _dragPointer;
  var _tickScheduled = false;
  late final MouseTrackerAnnotation _annotation;

  @override
  MouseTrackerAnnotation get annotation => _annotation;

  /// The layout of the text as currently shown.
  DisplayMap get map => _map;

  /// The first visible row.
  int get firstRow => _scroll.offset.round();

  /// The first visible column of a single-line editor.
  int get firstColumn => _firstColumn;

  /// How many rows the viewport shows: the box's height, capped at the
  /// snapshot's row limit.
  int get viewportRows =>
      math.min(size.height.toInt(), _snapshot.maxLines ?? size.height.toInt());

  /// Shows [value], laid out from the last snapshot through [changes] when
  /// they are known.
  void update(EditorSnapshot value, {ChangeSet? changes}) {
    final previous = _snapshot;
    _snapshot = value;
    final moved =
        value.selection != previous.selection || value.text != previous.text;
    if (value.needsLayoutAfter(previous)) {
      _pendingChanges =
          _mapIsCurrent && _pendingChanges != null && changes != null
          ? _pendingChanges!.compose(changes)
          : null;
      _mapIsCurrent = false;
      _revealPending = _revealPending || moved;
      markNeedsLayout();
      return;
    }
    if (moved && hasSize) _revealCursor(_scroll.jumpTo);
    markNeedsPaint();
  }

  /// Scrolls the rows of a multiline editor.
  ScrollController get scroll => _scroll;

  set scroll(ScrollController value) {
    if (identical(value, _scroll)) return;
    _scroll
      ..removeListener(markNeedsPaint)
      ..detach(this);
    _scroll = value
      ..attach(this)
      ..addListener(markNeedsPaint);
    markNeedsLayout();
  }

  /// Scrolls by [rows] without moving the cursor.
  void scrollBy(int rows) => _scroll.scrollBy(rows.toDouble());

  @override
  bool handleMouseWheel(MouseEvent event) {
    if (!_snapshot.multiline) return false;
    switch (event.button) {
      case MouseButton.wheelUp:
        scrollBy(-wheelRows);
      case MouseButton.wheelDown:
        scrollBy(wheelRows);
      case MouseButton.left || MouseButton.middle || MouseButton.right:
        return false;
    }
    return true;
  }

  @override
  bool hitTest(HitTestResult result, {required Offset position}) {
    final bounds = Rect.fromLTWH(0, 0, size.width, size.height);
    if (!bounds.contains(position)) return false;
    if (result is MouseHitTestResult) {
      result.addWithPosition(target: this, localPosition: position);
    }
    return true;
  }

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _annotation.validForMouseTracker = true;
  }

  @override
  void detach() {
    _annotation.validForMouseTracker = false;
    _dragPointer = null;
    super.detach();
  }

  @override
  void dispose() {
    _dragPointer = null;
    _scroll
      ..removeListener(markNeedsPaint)
      ..detach(this);
    super.dispose();
  }

  @override
  void performLayout() {
    final width = constraints.maxWidth.isFinite
        ? constraints.maxWidth.toInt()
        : 80;
    _map
      ..width = _snapshot.multiline ? math.max(1, width - 1) : null
      ..update(
        _snapshot.displayText,
        changes: _mapIsCurrent ? null : _pendingChanges,
        chips: _snapshot.chips,
      );
    _pendingChanges = ChangeSet.empty(_map.text.length);
    _mapIsCurrent = true;
    final rows = _map.visualLineCount;
    final maxRows = _snapshot.maxLines ?? constraints.maxHeight.toInt();
    size = constraints.constrain(
      Size(width.toDouble(), math.min(rows, maxRows).toDouble()),
    );
    _layoutScroll(rows);
  }

  void _layoutScroll(int rows) {
    if (_revealPending) {
      _revealPending = false;
      _revealCursor((offset) => _scroll.correctBy(offset - _scroll.offset));
    }
    _scroll.updateMetrics(
      minScrollExtent: 0,
      maxScrollExtent: math.max(0, rows - viewportRows).toDouble(),
      viewportDimension: viewportRows.toDouble(),
    );
  }

  /// Scrolls so the cursor is inside the viewport, moving rows through
  /// [scrollTo] and columns directly.
  void _revealCursor(void Function(double offset) scrollTo) {
    final head = _map.offsetToCell(_snapshot.selection.main.head);
    final hidden = math.max(0, _map.visualLineCount - viewportRows);
    final current = _scroll.offset.round().clamp(0, hidden);
    final row = _reveal(head.row, current, viewportRows);
    if (row != _scroll.offset.round()) scrollTo(row.toDouble());
    _firstColumn = _snapshot.multiline
        ? 0
        : _reveal(head.column, _firstColumn, _textColumns);
  }

  /// The first visible unit after bringing [target] into a window of
  /// [extent] units starting at [first].
  static int _reveal(int target, int first, int extent) {
    if (target < first) return target;
    if (target >= first + extent) return target - extent + 1;
    return first;
  }

  /// Columns the text may occupy, leaving one for the cursor past the end.
  int get _textColumns => math.max(1, size.width.toInt() - 1);

  EditorCell get _cursorCell => _viewportCell(_snapshot.selection.main.head);

  /// Where [offset] is drawn, relative to the visible rows and columns.
  EditorCell _viewportCell(int offset) {
    final cell = _map.offsetToCell(offset);
    return EditorCell(
      row: cell.row - firstRow,
      column: cell.column - _firstColumn,
    );
  }

  @override
  void paint(TerminalCanvas canvas, Offset offset) {
    super.paint(canvas, offset);
    if (_snapshot.text.isEmpty && _snapshot.placeholder != null) {
      _paintPlaceholder(canvas, offset);
    } else {
      _paintText(canvas, offset);
    }
    _paintRemoteCursors(canvas, offset);
    if (_snapshot.cursor case final shape?) {
      _declareCursor(canvas, offset, shape);
    }
  }

  /// Each remote actor's head, in its style over the text's.
  void _paintRemoteCursors(TerminalCanvas canvas, Offset offset) {
    final base = _snapshot.style ?? const TextStyle();
    for (final cursor in _snapshot.remoteCursors) {
      final cell = _viewportCell(cursor.head);
      if (cell.row < 0 || cell.row >= viewportRows) continue;
      if (cell.column < 0 || cell.column >= _textColumns) continue;
      canvas.drawText(
        offset + Offset(cell.column.toDouble(), cell.row.toDouble()),
        _glyphAt(cursor.head),
        style: base.merge(_snapshot.theme.remoteStyle(cursor.actor)),
      );
    }
  }

  void _paintPlaceholder(TerminalCanvas canvas, Offset offset) {
    final style =
        _snapshot.placeholderStyle ?? const TextStyle(color: Colors.gray);
    var column = 0;
    for (final grapheme in _snapshot.placeholder!.characters) {
      final width = UnicodeWidth.graphemeWidth(grapheme);
      if (column + width > size.width) break;
      canvas.drawText(
        offset + Offset(column.toDouble(), 0),
        grapheme,
        style: style,
      );
      column += width;
    }
  }

  void _paintText(TerminalCanvas canvas, Offset offset) {
    final base = _snapshot.style ?? const TextStyle();
    for (final line in _map.linesInRange(firstRow, viewportRows)) {
      final row = offset.dy + line.row - firstRow;
      final styles = _StyledRuns(_runsIn(line), base, _snapshot);
      var column = -_firstColumn;
      for (final unit in _map.unitsOf(line)) {
        if (column + unit.width > _textColumns) break;
        if (column >= 0) {
          canvas.drawText(
            Offset(offset.dx + column, row),
            unit.text,
            style: styles.at(unit.start),
          );
        }
        column += unit.width;
      }
    }
  }

  List<DecorationRun> _runsIn(VisualLine line) {
    final span = Span(line.start, line.end);
    return mergeDecorations(_snapshot.decorations(span), span);
  }

  /// Asks the frame for a [shape] cursor at the head, when it is inside
  /// the viewport.
  void _declareCursor(TerminalCanvas canvas, Offset offset, CursorShape shape) {
    final cell = _cursorCell;
    if (cell.row < 0 || cell.row >= viewportRows) return;
    canvas.setCursor(
      offset + Offset(cell.column.toDouble(), cell.row.toDouble()),
      shape: shape,
    );
  }

  /// The first cell of the unit at [offset], or a space past the end of a
  /// line.
  String _glyphAt(int offset) =>
      _map.unitAt(offset)?.text.characters.first ?? ' ';

  void _handleGesture(GestureUpdate update) {
    switch (update) {
      case GestureBegan(:final anchor, :final modifiers):
        _dragPointer = null;
        _autoScroll.arm(_viewport, anchor, _dragAxis);
        onClick(
          Press(_cellAt(anchor), at: _clock.now(), shift: modifiers.shift),
        );
      case GestureDragged(:final position):
        _dragPointer = position;
        _followPointer();
      case GestureEnded():
        _dragPointer = null;
        onClick(const Release());
      case GestureCancelled():
        _dragPointer = null;
        onClick(const CancelGesture());
    }
  }

  /// The visible rows and columns, in terminal coordinates.
  Rect get _viewport {
    final origin = globalPaintOffsetOf(this);
    return Rect.fromLTWH(
      origin.dx,
      origin.dy,
      size.width,
      viewportRows.toDouble(),
    );
  }

  Axis get _dragAxis => _snapshot.multiline ? Axis.vertical : Axis.horizontal;

  /// Scrolls toward the dragged pointer when it sits in an edge band, then
  /// extends the selection to the cell under it; keeps ticking each frame
  /// while the pointer stays in the band.
  void _followPointer() {
    final pointer = _dragPointer;
    if (pointer == null) return;
    final units = _autoScroll.step(_viewport, pointer, _dragAxis);
    if (units != 0) _scrollDrag(units);
    onClick(Drag(_cellAt(pointer)));
    if (_autoScroll.scrolling) _scheduleTick();
  }

  /// Moves the view by [units] rows, or columns in a single-line editor,
  /// keeping the end of the text in reach.
  void _scrollDrag(int units) {
    if (_snapshot.multiline) {
      scrollBy(units);
      return;
    }
    final lineWidth = _map.offsetToCell(_map.text.length).column;
    final lastFirst = math.max(0, lineWidth - _textColumns + 1);
    _firstColumn = (_firstColumn + units).clamp(0, lastFirst);
    markNeedsPaint();
  }

  void _scheduleTick() {
    if (_tickScheduled) return;
    _tickScheduled = true;
    SchedulerBinding.instance.scheduleFrameCallback((_) {
      _tickScheduled = false;
      _followPointer();
    });
  }

  /// The editor cell under the terminal position [global], clamped to the
  /// visible rows of a multiline editor or the visible columns of a
  /// single-line one; a drag past that edge scrolls instead.
  EditorCell _cellAt(Offset global) {
    final origin = globalPaintOffsetOf(this);
    final row = (global.dy - origin.dy).toInt();
    final column = (global.dx - origin.dx).toInt();
    if (!_snapshot.multiline) {
      return EditorCell(
        row: 0,
        column: column.clamp(0, _textColumns - 1) + _firstColumn,
      );
    }
    return EditorCell(
      row: row.clamp(0, viewportRows - 1) + firstRow,
      column: column.clamp(-1, size.width.toInt()),
    );
  }
}

/// The style of each offset on one row, from its runs.
final class _StyledRuns {
  _StyledRuns(this.runs, this.base, EditorSnapshot snapshot)
    : styles = [
        for (final run in runs)
          snapshot.theme.resolve(
            run.kinds,
            base: base,
            selectionColor: snapshot.selectionColor,
            onSelectionColor: snapshot.onSelectionColor,
          ),
      ];

  final List<DecorationRun> runs;
  final TextStyle base;
  final List<TextStyle> styles;
  var _index = 0;

  /// The style at [offset], which never moves backward on a row.
  TextStyle at(int offset) {
    while (_index < runs.length && runs[_index].span.end <= offset) {
      _index++;
    }
    if (_index < runs.length && runs[_index].span.contains(offset)) {
      return styles[_index];
    }
    return base;
  }
}
