import 'package:conversation_protocol/conversation_protocol.dart';
import 'package:intentions/intentions.dart';
import 'package:tool_protocol/tool_protocol.dart';

/// What Escape stops while the zone has focus.
@model
sealed class ZoneEscape {
  const ZoneEscape();
}

/// The highlighted subagent, which is still running.
@model
final class StopsSubagent extends ZoneEscape {
  const StopsSubagent(this.id);

  final AgentSessionId id;
}

/// The highlighted job.
@model
final class StopsJob extends ZoneEscape {
  const StopsJob(this.job);

  final JobRunningInBackground job;
}

/// The highlight rests on nothing Escape can stop.
@model
final class NothingToStop extends ZoneEscape {
  const NothingToStop();
}
