import 'package:intentions/intentions.dart';
import 'package:shell_repository/src/session/recorded_shell.dart';

/// What asking for a record put back on a terminal came to.
@model
sealed class ReplayResult {
  const ReplayResult();
}

/// The record was there and is parsed onto [shell].
@model
final class ReplayReady extends ReplayResult {
  const ReplayReady(this.shell);

  final RecordedShell shell;
}

/// Nothing was recorded at that path.
@model
final class NoReplay extends ReplayResult {
  const NoReplay();
}
