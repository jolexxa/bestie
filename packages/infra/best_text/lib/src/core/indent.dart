import 'package:meta/meta.dart';

/// How the host wants Tab, Shift+Tab, Enter and Backspace to treat
/// indentation. Off, the editor consumes none of them specially.
@immutable
final class IndentPolicy {
  /// Indent with [unit], copying a line's indentation onto the next one
  /// when [autoIndent] is set.
  const IndentPolicy({required this.unit, this.autoIndent = true})
    : assert(unit != '', 'An indent unit is at least one character');

  /// No indentation handling at all.
  const IndentPolicy.off() : unit = '', autoIndent = false;

  /// What one level of indentation is: spaces or a tab.
  final String unit;

  /// Whether Enter carries the current line's indentation forward.
  final bool autoIndent;

  /// True when the policy handles Tab and Shift+Tab.
  bool get isOn => unit.isNotEmpty;

  /// The whitespace [line] starts with.
  static String leadingWhitespace(String line) {
    var end = 0;
    while (end < line.length && (line[end] == ' ' || line[end] == '\t')) {
      end++;
    }
    return line.substring(0, end);
  }

  /// How many characters one Shift+Tab removes from the start of [line]:
  /// a whole [unit] when the line starts with one, otherwise the leading
  /// spaces up to the unit's length.
  int outdentLength(String line) {
    if (line.startsWith(unit)) return unit.length;
    var count = 0;
    while (count < unit.length && count < line.length && line[count] == ' ') {
      count++;
    }
    return count;
  }

  @override
  bool operator ==(Object other) =>
      other is IndentPolicy &&
      other.unit == unit &&
      other.autoIndent == autoIndent;

  @override
  int get hashCode => Object.hash(unit, autoIndent);
}
