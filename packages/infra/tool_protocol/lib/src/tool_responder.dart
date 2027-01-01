import 'package:tool_protocol/src/models/job.dart';
import 'package:tool_protocol/src/models/tool_call_identity.dart';
import 'package:tool_protocol/src/tool_definitions.dart';
import 'package:tool_protocol/src/tool_requester.dart';

/// Feature-level owner of the jobs started by its tool vocabulary.
abstract interface class ToolResponder {
  ToolDefinitions get definitions;

  Future<Job> respond(ToolCallInvocation invocation, ToolDispatch dispatch);
}

/// A responder that can require sole access to the local GPU. Exclusive
/// jobs must keep their settlement pending until the device is released.
abstract interface class GpuToolResponder implements ToolResponder {
  bool requiresGpu(ToolCallInvocation invocation);
}

/// Immutable context for one responder invocation.
final class ToolCallInvocation {
  ToolCallInvocation({
    required this.identity,
    required this.toolName,
    required this.outputPath,
    required this.maxOutputChars,
    required Map<String, Object?> arguments,
  }) : arguments = _snapshot(arguments);

  static Map<String, Object?> _snapshot(Map<String, Object?> object) =>
      Map.unmodifiable({
        for (final field in object.entries) field.key: _freeze(field.value),
      });

  static Object? _freeze(Object? value) => switch (value) {
    null || String() || num() || bool() => value,
    Map<String, Object?>() => _snapshot(value),
    List<Object?>() => List<Object?>.unmodifiable(value.map(_freeze)),
    _ => throw ArgumentError('Tool arguments must be JSON values.'),
  };

  final ToolCallIdentity identity;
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
    toolName: toolName,
    outputPath: outputPath,
    maxOutputChars: maxOutputChars,
    arguments: {...arguments, 'path': path},
  );
}

/// Preparation is synchronous so the job can be registered before any wait.
abstract interface class PreparingResponder implements GpuToolResponder {
  PreparedInvocation? prepare(
    ToolCallInvocation invocation,
    ToolDispatch dispatch,
  );
}

/// A cancellable launch with authorization before resource acquisition.
abstract interface class PreparedInvocation {
  Future<JobFailed?> authorize();
  void cancel();
  Future<Job> launch();
}
