import 'package:agent_runtime_protocol/agent_runtime_protocol.dart';
import 'package:intentions/intentions.dart';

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
  const RuntimeBindingFailed(this.reason);
  final AgentRuntimeRejectionReason reason;
}
