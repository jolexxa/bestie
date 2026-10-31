import 'package:intentions/intentions.dart';

/// Outcome of asking an agent to stop.
@model
sealed class AgentStopResult {
  const AgentStopResult();
}

/// The agent's turn is being cancelled; its parent hears it stopped by
/// message once the run is over.
@model
final class AgentStopping extends AgentStopResult {
  const AgentStopping();
}

/// No running agent goes by that id.
@model
final class AgentNotRunning extends AgentStopResult {
  const AgentNotRunning();
}
