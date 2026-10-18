import 'package:agent_runtime_protocol/agent_runtime_protocol.dart';
import 'package:completion_protocol/completion_protocol.dart';

CompletionTool toCompletionTool(ToolDefinition definition) => CompletionTool(
  name: definition.name,
  description: definition.description,
  parameters: definition.parameters,
);

/// Mints the call's id: providers only promise ids unique within one
/// response.
ToolCall toToolCall(
  CompletionToolCall call, {
  required String Function() mint,
}) => ToolCallDefault(
  id: mint(),
  name: call.name,
  arguments: call.arguments,
);
