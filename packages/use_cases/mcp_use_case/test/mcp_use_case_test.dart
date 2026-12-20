import 'dart:async';

import 'package:mcp_repository/mcp_repository.dart';
import 'package:mcp_use_case/mcp_use_case.dart';
import 'package:mocktail/mocktail.dart';
import 'package:test/test.dart';
import 'package:tool_protocol/tool_protocol.dart';

class _Repository extends Mock implements McpRepository {}

void main() {
  setUpAll(() => registerFallbackValue(McpCancellation()));
  const call = ToolCallInvocation(
    conversationId: 'chat',
    agentId: 'primary',
    callId: '1',
    toolName: 'notes',
    outputPath: '/tmp/out',
    maxOutputChars: 100,
    arguments: {},
  );
  const discovery = McpConnected({
    'notes': McpTool('notes', 'List', {'type': 'object'}),
  });

  test('returns a stoppable job while the server is still working', () async {
    final repository = _Repository();
    final answer = Completer<McpResult>();
    when(
      () => repository.invoke('notes', any(), any()),
    ).thenAnswer((_) => answer.future);
    final responder = McpUseCase(repository, discovery);
    expect(responder.definitions.definitionFor('notes')?.parameters, {
      'type': 'object',
    });
    final job = await responder.respond(call);
    job.stop();
    answer.complete(const McpSucceeded('too late'));
    expect(await job.settled, isA<JobCanceled>());
    expect(job.outcome, isA<JobCanceled>());
  });

  test('returns server errors to the agent', () async {
    final repository = _Repository();
    when(
      () => repository.invoke('notes', any(), any()),
    ).thenAnswer((_) async => const McpFailed('missing'));
    final job = await McpUseCase(repository, discovery).respond(call);
    expect((await job.settled as JobFailed).message, 'missing');
  });
}
