import 'dart:async';

import 'package:intentions/intentions.dart';
import 'package:shell_repository/src/session/terminal_surface.dart';
import 'package:terminal_screen/terminal_screen.dart';

/// A stored transcript put back on a terminal of its own, or the screen a
/// shell left behind when it exited.
@model
final class RecordedShell implements TerminalSurface {
  RecordedShell({
    required Screen screen,
    required this.totalLines,
    required this.totalChars,
    required bool clippedAtStart,
  }) : _screen = screen,
       _clippedAtStart = clippedAtStart,
       _rows = screen.rows,
       _cols = screen.cols;

  final Screen _screen;
  final bool _clippedAtStart;
  int _rows;
  int _cols;
  final _changes = StreamController<void>.broadcast();

  /// Lines the whole record holds, on screen or not.
  final int totalLines;

  /// Characters the whole record holds, on screen or not.
  final int totalChars;

  /// Whether the record's beginning is on disk only.
  bool get clipped => _clippedAtStart || _screen.evictedSelectionChars > 0;

  @override
  Stream<void> get changes => _changes.stream;

  @override
  Screen? get screen => _screen;

  /// Always: a transcript is by definition of something already over.
  @override
  bool get exited => true;

  @override
  int get viewOffset => _screen.viewOffset;

  @override
  int setViewOffset(int offset) => _screen.setViewOffset(offset);

  /// Nothing: there is no child behind a transcript to type at.
  @override
  void write(List<int> bytes) {}

  @override
  void resize({required int rows, required int cols}) {
    if (rows == _rows && cols == _cols) return;
    _rows = rows;
    _cols = cols;
    _screen.resize(rows: rows, cols: cols);
    _publish();
  }

  void _publish() {
    if (!_changes.isClosed) _changes.add(null);
  }

  /// Releases the replay. Idempotent.
  Future<void> dispose() => _changes.close();
}
