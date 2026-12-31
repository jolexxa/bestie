import 'package:agents_use_case/agents_use_case.dart';
import 'package:intentions/intentions.dart';
import 'package:sandbox_use_case/sandbox_use_case.dart';
import 'package:shell_use_case/shell_use_case.dart';
import 'package:tool_protocol/tool_protocol.dart';
import 'package:tools_use_case/tools_use_case.dart';

/// The agent needs its vocabulary before its own tool responder exists.
@model
final class SessionTools {
  factory SessionTools(Iterable<ToolResponder> responders) {
    final external = List<ToolResponder>.unmodifiable(responders);
    final shared = [
      ...utilityToolDefinitions,
      ...shellToolDefinitions.definitions,
      ...sandboxToolDefinitions.definitions,
      for (final responder in external) ...responder.definitions.definitions,
    ];
    return SessionTools._(
      external,
      ToolDefinitions([...shared, ...primaryAgentToolDefinitions.definitions]),
      ToolDefinitions([...shared, ...subagentAgentToolDefinitions.definitions]),
    );
  }

  const SessionTools._(this._external, this.primary, this.subagent);

  final List<ToolResponder> _external;

  final ToolDefinitions primary;
  final ToolDefinitions subagent;
  ToolDefinitions get voice => voiceAgentToolDefinitions;

  ToolBindingFailed? get conflict {
    for (final catalog in [primary, subagent]) {
      final names = <String>{};
      for (final tool in catalog.definitions) {
        if (!names.add(tool.name)) {
          return ToolBindingFailed('Duplicate tool name: ${tool.name}');
        }
        if (primary.definitionFor(tool.name) != tool) {
          return ToolBindingFailed('Inconsistent subagent tool: ${tool.name}');
        }
      }
    }

    return null;
  }

  ToolBinding bind(Iterable<ToolResponder> builtIns) {
    if (conflict case final failure?) return failure;
    final routes = <String, ToolResponder>{};
    for (final responder in builtIns.followedBy(_external)) {
      for (final tool in responder.definitions.definitions) {
        if (primary.definitionFor(tool.name) != tool) {
          return ToolBindingFailed('Unexpected tool definition: ${tool.name}');
        }
        if (routes.containsKey(tool.name)) {
          return ToolBindingFailed('Duplicate responder: ${tool.name}');
        }
        routes[tool.name] = responder;
      }
    }
    for (final tool in primary.definitions) {
      if (!routes.containsKey(tool.name)) {
        return ToolBindingFailed('Missing responder: ${tool.name}');
      }
    }
    return ToolsBound(Map.unmodifiable(routes));
  }
}

@model
sealed class ToolBinding {
  const ToolBinding();
}

@model
final class ToolsBound extends ToolBinding {
  const ToolsBound(this.routes);
  final Map<String, ToolResponder> routes;
}

@model
final class ToolBindingFailed extends ToolBinding {
  const ToolBindingFailed(this.reason);
  final String reason;
}
