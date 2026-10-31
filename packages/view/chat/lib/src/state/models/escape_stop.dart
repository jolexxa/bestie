import 'package:intentions/intentions.dart';

/// What a bare Escape stops for the viewed agent: its jobs first, then the
/// subagents it started.
@model
sealed class EscapeStop {
  const EscapeStop();
}

/// The viewed agent has background jobs running.
@model
final class StopsJobs extends EscapeStop {
  const StopsJobs();
}

/// The viewed agent has no jobs running, but subagents it started are.
@model
final class StopsSubagents extends EscapeStop {
  const StopsSubagents();
}

/// Nothing of the viewed agent's is running for Escape to stop.
@model
final class PassesEscape extends EscapeStop {
  const PassesEscape();
}
