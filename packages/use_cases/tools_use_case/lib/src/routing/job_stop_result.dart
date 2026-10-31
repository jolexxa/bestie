import 'package:intentions/intentions.dart';

/// Outcome of asking jobs to stop.
@model
sealed class JobStopResult {
  const JobStopResult();
}

/// The jobs were asked to stop; each reports how it ended once it settles.
@model
final class JobsStopping extends JobStopResult {
  const JobsStopping();
}

/// Nothing asked for was running.
@model
final class NoJobsRunning extends JobStopResult {
  const NoJobsRunning();
}
