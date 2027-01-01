import 'package:agent_runtime_protocol/agent_runtime_protocol.dart';
import 'package:intentions/intentions.dart';
import 'package:tool_protocol/tool_protocol.dart';

@model
sealed class RuntimeBinding {
  const RuntimeBinding();
}

@model
final class RuntimeBound extends RuntimeBinding {
  const RuntimeBound();
}

@model
final class RuntimeDetached extends RuntimeBinding {
  const RuntimeDetached();
}

@model
final class RuntimeBindingFailed extends RuntimeBinding {
  const RuntimeBindingFailed(this.reason, {this.unresolvedJobs = const {}});
  final Set<ToolCallIdentity> unresolvedJobs;
  final AgentRuntimeRejectionReason reason;
}
