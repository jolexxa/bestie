import 'package:intentions/intentions.dart';
import 'package:shell_repository/shell_repository.dart';

/// Shared mutable data stored on the shell call blackboard.
@model
class ShellCallData {
  ShellCallData({required this.toolCallId, required this.agentId});

  /// The call whose shell this follows.
  final String toolCallId;

  /// The agent that made the call.
  final String agentId;

  /// The live shell that call holds now, or null while it holds none.
  TerminalSurface? session;

  /// The replay held once the live shell is gone. Owned by the use case,
  /// only drawn here.
  RecordedShell? recorded;

  /// How much of a record is being read, as it sits on disk, or null while
  /// none is.
  int? reading;

  /// What there is to draw: the live shell, else its recorded replay, else
  /// null.
  TerminalSurface? get surface => session ?? recorded;
}
