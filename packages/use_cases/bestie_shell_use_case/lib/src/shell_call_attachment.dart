import 'package:intentions/intentions.dart';
import 'package:shell_repository/shell_repository.dart';

/// What a tool call has to show of the shell it ran in: a live shell, a record
/// being read back, or nothing — the answers to one question, on one stream.
@model
sealed class ShellCallAttachment {
  const ShellCallAttachment();
}

/// The call holds a live shell.
@model
final class ShellCallLive extends ShellCallAttachment {
  const ShellCallLive(this.session);

  /// The shell itself, which is already drawable and already changing.
  final TerminalSurface session;
}

/// The call left a record, and it is being read and parsed off the main
/// isolate — draw the chrome now, the contents follow.
@model
final class ShellCallReading extends ShellCallAttachment {
  const ShellCallReading({required this.bytes});

  /// How much of a record is on its way, as it sits on disk.
  final int bytes;
}

/// The record is on a terminal ready to draw.
@model
final class ShellCallReplay extends ShellCallAttachment {
  const ShellCallReplay(this.surface);

  final RecordedShell surface;
}

/// The call ran no shell, or belongs to a conversation whose records have
/// been let go of.
@model
final class ShellCallNone extends ShellCallAttachment {
  const ShellCallNone();
}
