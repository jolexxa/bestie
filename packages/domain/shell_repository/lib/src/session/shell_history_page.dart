import 'package:intentions/intentions.dart';
import 'package:tool_protocol/tool_protocol.dart';

/// A window onto a session's history.
@model
final class ShellHistoryPage {
  const ShellHistoryPage({
    required this.body,
    required this.totalLines,
    this.isLive = false,
  });

  /// A window that reached nothing.
  ShellHistoryPage.empty({
    required int at,
    required int totalChars,
    required this.totalLines,
    this.isLive = false,
  }) : body = Excerpt(
         text: '',
         start: CharPlace(at),
         extent: CharPlace(totalChars),
       );

  /// The characters read, placed in the whole of the history — settled
  /// and live together.
  final Excerpt<CharPlace> body;

  /// Lines the history holds.
  final int totalLines;

  /// Whether something was still writing to the history when this was
  /// read.
  final bool isLive;
}
