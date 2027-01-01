import 'package:agent_runtime_protocol/agent_runtime_protocol.dart';
import 'package:completion_protocol/completion_protocol.dart';
import 'package:json_schema/json_schema.dart';
import 'package:tool_protocol/tool_protocol.dart' show coerceArguments;

CompletionTool toCompletionTool(ToolDefinition definition) => CompletionTool(
  name: definition.name,
  description: definition.description,
  parameters: definition.parameters,
);

sealed class ToolCallMapping {
  const ToolCallMapping();
}

final class VerifiedCall extends ToolCallMapping {
  const VerifiedCall(this.call, this.definition);
  final ToolDefinition definition;
  final ToolCall call;
}

final class InvalidCall extends ToolCallMapping {
  const InvalidCall(this.source, this.reason);
  final CompletionToolCall source;
  final String reason;
}

/// A wire id identifies one member of a response. Only validated arguments
/// receive a new id for placement in history.
ToolCallMapping toToolCall(
  CompletionToolCall call, {
  required List<ToolDefinition> definitions,
  required String Function() mint,
}) {
  final matches = definitions.where((tool) => tool.name == call.name);
  if (call.id.trim().isEmpty ||
      call.name.trim().isEmpty ||
      matches.length != 1) {
    return InvalidCall(call, 'Missing or ambiguous tool identity.');
  }
  final parsed = call.arguments;
  if (parsed == null) {
    return InvalidCall(call, 'Expected a JSON argument object.');
  }
  final definition = matches.single;
  final arguments = coerceArguments(definition, parsed);
  if (!_finite(arguments)) {
    return InvalidCall(call, 'Arguments contain a non-finite number.');
  }
  try {
    // Synchronous validation resolves references within the supplied
    // document and rejects unresolved remote references without I/O.
    final schema = JsonSchema.create(definition.parameters);
    if (!schema.validate(arguments).isValid) {
      return InvalidCall(call, 'Arguments do not match the tool schema.');
    }
  } on Object {
    return InvalidCall(call, 'Could not validate the tool schema.');
  }
  return VerifiedCall(
    ToolCallDefault(
      id: mint(),
      name: call.name,
      arguments: Map.unmodifiable(arguments),
    ),
    definition,
  );
}

bool _finite(Object? value) => switch (value) {
  num() => value.isFinite,
  Map<String, Object?>() => value.values.every(_finite),
  List<Object?>() => value.every(_finite),
  _ => true,
};
