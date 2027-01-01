import 'package:tool_protocol/src/models/job.dart';
import 'package:tool_protocol/src/models/tool_call_identity.dart';
import 'package:tool_protocol/src/tool_definitions.dart';
import 'package:tool_protocol/src/tool_requester.dart';

/// Feature-level owner of the jobs started by its tool vocabulary.
abstract interface class ToolResponder {
  ToolDefinitions get definitions;

  Future<Job> respond(ToolCallInvocation invocation);
}

/// A responder that can require sole access to the local GPU. Exclusive
/// jobs must keep their settlement pending until the device is released.
abstract interface class GpuToolResponder implements ToolResponder {
  bool requiresGpu(ToolCallInvocation invocation);
}

/// Immutable context for one responder invocation.
final class ToolCallInvocation {
  const ToolCallInvocation({
    required this.identity,
    required this.toolName,
    required this.outputPath,
    required this.maxOutputChars,
    required this.arguments,
    this.dispatch,
  });

  final ToolCallIdentity identity;
  final ToolDispatch? dispatch;
  String get conversationId => identity.conversationId;
  String get agentId => identity.agentId;
  String get callId => identity.callId;
  final String toolName;
  final String outputPath;

  /// Tool call response cap. Going over fails the call.
  final int maxOutputChars;

  final Map<String, Object?> arguments;

  ToolCallInvocation withPath(String path) => ToolCallInvocation(
    identity: identity,
    dispatch: dispatch,
    toolName: toolName,
    outputPath: outputPath,
    maxOutputChars: maxOutputChars,
    arguments: {...arguments, 'path': path},
  );
}

/// Preparation is synchronous so the job can be registered before any wait.
abstract interface class PreparingResponder implements GpuToolResponder {
  PreparedInvocation? prepare(ToolCallInvocation invocation);
}

/// A cancellable launch with authorization before resource acquisition.
abstract interface class PreparedInvocation {
  Future<JobFailed?> authorize();
  void cancel();
  Future<Job> launch();
}
