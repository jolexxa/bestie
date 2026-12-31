import 'package:command_protocol/src/pane.dart';
import 'package:meta/meta.dart';

/// Outcome of invoking a command.
@immutable
sealed class CommandResult {
  const CommandResult();
}

final class CommandRan extends CommandResult {
  const CommandRan();
}

final class CommandRejected extends CommandResult {
  const CommandRejected(this.reason);

  final String reason;
}

/// Continue in a live pane after an asynchronous preflight.
final class CommandShowPane extends CommandResult {
  const CommandShowPane(this.pane);
  final Pane pane;
}
