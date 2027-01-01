import 'package:completion_protocol/src/models/agent_identity.dart';
import 'package:completion_protocol/src/sessions/agent_close_outcome.dart';
import 'package:completion_protocol/src/sessions/agent_pool_report.dart';
import 'package:completion_protocol/src/sessions/agent_session_result.dart';

/// The per-agent sessions a completion endpoint holds alongside its
/// completions.
abstract interface class AgentSessions {
  /// Asks the endpoint to hold a session for [agent]. Never throws.
  Future<AgentSessionResult> open(AgentIdentity agent);

  /// Releases the session held for [agent].
  Future<AgentCloseOutcome> close(AgentIdentity agent);

  /// How the endpoint divides its context, reported whenever that changes.
  Stream<AgentPoolReport> get pool;

  /// Releases everything the sessions hold and ends [pool].
  Future<AgentCloseOutcome> dispose();
}
