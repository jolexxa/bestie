import 'dart:async';

import 'package:intentions/intentions.dart';
import 'package:mcp_repository/mcp_repository.dart';
import 'package:tool_protocol/tool_protocol.dart';

export 'src/mcp_config_keys.dart';
export 'src/mcp_config_use_case.dart';

@useCase
class McpUseCase implements ToolResponder {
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
  Future<Job> respond(ToolCallInvocation invocation) async =>
      _McpJob(_repository.invoke(invocation.toolName, invocation.arguments));
}

@PartOf(McpUseCase)
final class _McpJob implements Job {
  _McpJob(this._call) {
    unawaited(
      _call.result.then(
        (result) => _finish(switch (result) {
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
  final _done = Completer<JobOutcome>();

  @override
  JobOutcome? outcome;
  @override
  Future<JobOutcome> get settled => _done.future;
  @override
  final Future<String> inBackground = Completer<String>().future;

  @override
  void stop() {
    if (_done.isCompleted) return;
    _finish(const JobCanceled('MCP call cancelled.'));
    _call.cancel();
  }

  void _finish(JobOutcome value) {
    if (_done.isCompleted) return;
    outcome = value;
    _done.complete(value);
  }
}
