import 'package:intentions/intentions.dart';

@model
sealed class CommandSessionOutput {
  const CommandSessionOutput();
}

/// The session changed without changing state; a new snapshot is due.
@model
final class SessionChanged extends CommandSessionOutput {
  const SessionChanged();
}
