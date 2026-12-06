import 'package:meta/meta.dart';

/// Feature-owned information used to open a command at a specific place.
///
/// The command session carries this value without interpreting it, keeping
/// feature types out of the generic command protocol and session. A flow
/// opts into context through its context-aware step and acceptance predicate.
@immutable
abstract class CommandLaunchContext {
  const CommandLaunchContext();
}

/// A request to open one command directly, rather than the command browser.
@immutable
final class CommandOpenRequest {
  const CommandOpenRequest(this.commandId, {this.launchContext});

  final String commandId;
  final CommandLaunchContext? launchContext;
}

/// Why a direct command-open request could not be accepted.
enum CommandOpenFailure {
  unknownCommand,
  unavailable,
  sessionAlreadyOpen,
  unsupportedLaunchContext,
}

/// The synchronous outcome of a direct command-open request.
@immutable
sealed class CommandOpenResult {
  const CommandOpenResult();
}

/// The requested command is now active in the command session.
final class CommandOpened extends CommandOpenResult {
  const CommandOpened();
}

/// No command was opened; the existing session was left unchanged.
final class CommandOpenRejected extends CommandOpenResult {
  const CommandOpenRejected(this.failure, {this.reason});

  final CommandOpenFailure failure;
  final String? reason;
}
