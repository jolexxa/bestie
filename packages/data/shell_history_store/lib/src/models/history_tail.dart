import 'package:intentions/intentions.dart';
import 'package:terminal_screen/terminal_screen.dart';

/// The end of a recording drawn on a terminal, and the facts about the whole
/// it was cut from.
@model
final class ShellHistoryTail {
  const ShellHistoryTail({
    required this.screen,
    required this.totalLines,
    required this.totalChars,
    required this.clippedAtStart,
  });

  /// The terminal the end was drawn on.
  final Screen screen;

  /// Lines the whole recording holds, on screen or not.
  final int totalLines;

  /// Characters the whole recording holds, on screen or not.
  final int totalChars;

  /// Whether lines before the drawn end were left on disk.
  final bool clippedAtStart;
}
