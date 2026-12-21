import 'package:agents_use_case/agents_use_case.dart';
import 'package:bestie/src/app/tools/session_tools.dart';
import 'package:mocktail/mocktail.dart';
import 'package:sandbox_use_case/sandbox_use_case.dart';
import 'package:shell_use_case/shell_use_case.dart';
import 'package:test/test.dart';
import 'package:tool_protocol/tool_protocol.dart';
import 'package:tools_use_case/tools_use_case.dart';

class _Responder extends Mock implements ToolResponder {}

ToolResponder _responder(ToolDefinitions tools) {
  final responder = _Responder();
  when(() => responder.definitions).thenReturn(tools);
  return responder;
}

ToolResponder _notes(String name) => _responder(
  ToolDefinitions([
    ToolDefinition(
      name: name,
      description: 'Rename a note',
      parameters: const {'type': 'object'},
      onProgress: 'Renaming',
      onSuccess: 'Renamed',
      onError: 'Rename failed',
    ),
  ]),
);

void main() {
  late List<ToolResponder> builtIns;
  setUp(() {
    builtIns = [
      _responder(ToolDefinitions(utilityToolDefinitions)),
      _responder(shellToolDefinitions),
      _responder(sandboxToolDefinitions),
      _responder(primaryAgentToolDefinitions),
    ];
  });

  test('routes both catalogs and keeps delegation primary-only', () {
    final a = _notes('mcp__a__rename');
    final b = _notes('mcp__b__rename');
    final tools = SessionTools([a, b]);
    final binding = tools.bind(builtIns) as ToolsBound;
    expect(
      binding.routes.keys,
      unorderedEquals(tools.primary.definitions.map((d) => d.name)),
    );
    expect(binding.routes['mcp__a__rename'], same(a));
    expect(binding.routes['mcp__b__rename'], same(b));
    expect(binding.routes[agentMessageName], same(builtIns.last));
    expect(
      tools.subagent.definitions,
      unorderedEquals([
        ...utilityToolDefinitions,
        ...shellToolDefinitions.definitions,
        ...sandboxToolDefinitions.definitions,
        agentMessageDefinition,
        viewImageDefinition,
        ...a.definitions.definitions,
        ...b.definitions.definitions,
      ]),
    );
    for (final name in [agentStartName, agentReadName, agentEndName]) {
      expect(binding.routes[name], same(builtIns.last));
      expect(tools.subagent.definitionFor(name), isNull);
    }
    final next = SessionTools([]).bind(builtIns) as ToolsBound;
    expect(next.routes, isNot(contains('mcp__a__rename')));
  });

  test('rejects collisions with built-ins and across servers', () {
    final notes = _notes('mcp__a__rename');
    for (final external in [
      [notes, _notes('mcp__a__rename')],
      [_notes(agentMessageName)],
      [_notes(agentStartName)],
    ]) {
      expect(SessionTools(external).bind(builtIns), isA<ToolBindingFailed>());
    }
  });

  test('rejects missing, duplicate, extra and inconsistent responders', () {
    final tools = SessionTools([]);
    for (final invalid in [
      builtIns.skip(1),
      [...builtIns, builtIns.first],
      [...builtIns, _notes('extra')],
      [...builtIns.take(3), _notes(agentStartName)],
    ]) {
      expect(tools.bind(invalid), isA<ToolBindingFailed>());
    }
  });
}
