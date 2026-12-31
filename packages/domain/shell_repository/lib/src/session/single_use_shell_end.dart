import 'package:intentions/intentions.dart';
import 'package:shell_repository/src/session/recorded_shell.dart';
import 'package:shell_repository/src/session/shell_history_page.dart';

/// What a single-use shell leaves when it is reaped.
@model
final class SingleUseShellEnd {
  const SingleUseShellEnd({
    required this.page,
    this.replay,
    this.released = true,
  });

  final bool released;

  /// The end of the whole record.
  final ShellHistoryPage page;

  /// The shell's own screen, if it was able to have one.
  final RecordedShell? replay;
}
