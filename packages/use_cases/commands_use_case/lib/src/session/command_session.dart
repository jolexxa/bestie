import 'package:command_protocol/command_protocol.dart';
import 'package:intentions/intentions.dart';
import 'package:meta/meta.dart';

/// Where the command session stands, as a snapshot a front end can draw.
@model
@immutable
sealed class CommandSession {
  const CommandSession();
}

/// No command list is up.
@model
final class CommandSessionClosed extends CommandSession {
  const CommandSessionClosed();
}

/// The command list is up, each entry following its command.
@model
final class CommandSessionBrowsing extends CommandSession {
  const CommandSessionBrowsing({required this.entries, required this.error});

  /// Every command in catalog order with what is known about it.
  final List<CommandEntry> entries;

  /// Why the last command run from the list was refused, if it was.
  final String? error;
}

/// A command is collecting one of its parameters.
@model
final class CommandSessionCollecting extends CommandSession {
  const CommandSessionCollecting({
    required this.command,
    required this.param,
    required this.options,
    required this.problem,
    required this.trail,
  });

  final Command command;
  final Param param;

  /// The choices listed for a choice param so far.
  final List<Option<Object?>> options;

  /// Why the last value offered for [param] was refused, if it was.
  final String? problem;

  /// The breadcrumb of the panes the command was opened from; empty when it
  /// was run from the command list.
  final List<String> trail;

  bool get fromPane => trail.isNotEmpty;
}

/// A command is running with its answers.
@model
final class CommandSessionInvoking extends CommandSession {
  const CommandSessionInvoking({
    required this.command,
    required this.running,
    required this.trail,
  });

  final Command command;

  /// What to show while the command runs, when it says.
  final String? running;

  /// The breadcrumb of the panes the command was opened from; empty when it
  /// was run from the command list.
  final List<String> trail;

  bool get fromPane => trail.isNotEmpty;
}

/// Panes are open, the visible one last.
@model
final class CommandSessionPane extends CommandSession {
  const CommandSessionPane({required this.trail, required this.panes});

  /// The breadcrumb: the opening command's group, then each pane's title.
  final List<String> trail;

  final List<PaneSnapshot> panes;

  PaneSnapshot get visible => panes.last;
}

/// A listed command with what the session knows about it.
@model
@immutable
final class CommandEntry {
  const CommandEntry({
    required this.command,
    required this.availability,
    required this.status,
  });

  final Command command;
  final Availability availability;
  final CommandStatus? status;
}

/// One open pane as the session sees it.
@model
@immutable
final class PaneSnapshot {
  const PaneSnapshot({
    required this.id,
    required this.pane,
    required this.content,
    required this.status,
    required this.error,
    required this.pendingAction,
    required this.listedQuery,
  });

  /// Stable for the pane's time on the stack.
  final int id;

  final Pane pane;

  /// The latest listing; null until the first one arrives.
  final PaneContent? content;

  final PaneStatus? status;

  /// Why the pane's last action or stream failed, if it did.
  final String? error;

  /// The action still running, if any; other actions wait for it.
  final PaneAction? pendingAction;

  /// The query the pane was last listed for; only a search pane uses it.
  final String listedQuery;

  bool get loading => content == null;
}
