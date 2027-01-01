import 'dart:async';

import 'package:intentions/intentions.dart';
import 'package:mcp_repository/mcp_repository.dart';
import 'package:tool_protocol/tool_protocol.dart';

export 'src/mcp_config_keys.dart';
export 'src/mcp_config_use_case.dart';

@useCase
class McpUseCase implements GpuToolResponder {
  McpUseCase(this._repository)
    : definitions = ToolDefinitions([
        for (final entry in _repository.tools.entries)
          ToolDefinition(
            name: entry.key,
            description: entry.value.description,
            parameters: entry.value.schema,
            onProgress: 'Calling ${entry.value.name}',
            onSuccess: 'Called ${entry.value.name}',
            onError: '${entry.value.name} failed',
          ),
      ]);

  final McpRepository _repository;
  @override
  final ToolDefinitions definitions;

  @override
  bool requiresGpu(ToolCallInvocation invocation) =>
      _repository.tools[invocation.toolName]?.meta?['gpu'] == 'exclusive';

  @override
  Future<Job> respond(
    ToolCallInvocation invocation,
    ToolDispatch dispatch,
  ) async => _McpJob(
    _repository.invoke(invocation.toolName, invocation.arguments),
    exclusive: requiresGpu(invocation),
  );
}

@PartOf(McpUseCase)
final class _McpJob implements Job {
  _McpJob(this._call, {required this.exclusive}) {
    unawaited(
      _call.result.then(
        (result) => _finish(switch (result) {
          McpOutcomeUnknown() || McpFailed(confirmed: false) when exclusive =>
            const JobReleaseUnknown('MCP did not confirm GPU release.'),
          McpSucceeded(:final text) => JobSucceeded(text),
          McpFailed(:final message) => JobFailed(message),
          McpOutcomeUnknown() => const JobFailed(
            'No confirmed MCP response. The action may have completed. '
            'Verify its effect before retrying.',
          ),
        }),
      ),
    );
  }

  final McpInvocation _call;
  final bool exclusive;
  final _done = Completer<JobOutcome>();

  @override
  JobOutcome? outcome;
  @override
  Future<JobOutcome> get settled => _done.future;
  @override
  final Future<String> inBackground = Completer<String>().future;

  @override
  void stop() {
    // Cancelling the RPC would discard the only acknowledgement of exit.
    if (_done.isCompleted || exclusive) return;
    _finish(const JobCanceled('MCP call cancelled.'));
    _call.cancel();
  }

  void _finish(JobOutcome value) {
    if (_done.isCompleted) return;
    outcome = value;
    _done.complete(value);
  }
}
