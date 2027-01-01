import 'dart:async';

import 'package:mcp_repository/mcp_repository.dart';
import 'package:mcp_use_case/mcp_use_case.dart';
import 'package:mocktail/mocktail.dart';
import 'package:test/test.dart';
import 'package:tool_protocol/tool_protocol.dart';

class _Repository extends Mock implements McpRepository {}

class _Dispatch extends Mock implements ToolDispatch {}

void main() {
  final permit = _Dispatch();
  final call = ToolCallInvocation(
    identity: const ToolCallIdentity(
      conversationId: 'chat',
      agentId: 'primary',
      responseId: 'r',
      callId: '1',
    ),
    toolName: 'notes',
    outputPath: '/tmp/out',
    maxOutputChars: 100,
    arguments: {},
  );
  const tools = {
    'notes': McpTool('notes', 'List', {'type': 'object'}),
  };

  test(
    'an exclusive tool retains its RPC until release is confirmed',
    () async {
      final repository = _Repository();
      when(() => repository.tools).thenReturn(const {
        'notes': McpTool(
          'notes',
          'List',
          {},
          meta: {'gpu': 'exclusive'},
        ),
      });
      final answer = Completer<McpResult>();
      when(() => repository.invoke('notes', any())).thenReturn(
        McpInvocation(answer.future, () => fail('lost acknowledgement')),
      );
      final responder = McpUseCase(repository);
      expect(responder.requiresGpu(call), isTrue);
      final job = await responder.respond(call, permit);
      job.stop();
      expect(job.outcome, isNull);
      answer.complete(const McpFailed('transport closed', confirmed: false));
      expect(await job.settled, isA<JobReleaseUnknown>());
    },
  );

  test('only tool metadata can reserve the GPU', () {
    final repository = _Repository();
    when(() => repository.tools).thenReturn(tools);
    final invocation = ToolCallInvocation(
      identity: const ToolCallIdentity(
        conversationId: 'chat',
        agentId: 'primary',
        responseId: 'r',
        callId: '2',
      ),
      toolName: 'notes',
      outputPath: '/tmp/out',
      maxOutputChars: 100,
      arguments: {'gpu': 'exclusive'},
    );
    expect(McpUseCase(repository).requiresGpu(invocation), isFalse);
  });

  test('returns a stoppable job while the server is still working', () async {
    final repository = _Repository();
    when(() => repository.tools).thenReturn(tools);
    var cancellations = 0;
    final answer = Completer<McpResult>();
    when(
      () => repository.invoke('notes', any()),
    ).thenReturn(McpInvocation(answer.future, () => cancellations++));
    final responder = McpUseCase(repository);
    expect(responder.definitions.definitionFor('notes')?.parameters, {
      'type': 'object',
    });
    final job = await responder.respond(call, permit);
    job
      ..stop()
      ..stop();
    expect(cancellations, 1);
    answer.complete(const McpSucceeded('too late'));
    expect(await job.settled, isA<JobCanceled>());
    expect(job.outcome, isA<JobCanceled>());
  });

  test('warns about an uncertain effect without repeating the call', () async {
    final repository = _Repository();
    when(() => repository.tools).thenReturn(tools);
    when(
      () => repository.invoke('notes', any()),
    ).thenReturn(McpInvocation(Future.value(const McpOutcomeUnknown()), () {}));
    final job = await McpUseCase(repository).respond(call, permit);
    expect(
      (await job.settled as JobFailed).message,
      contains('before retrying'),
    );
    verify(() => repository.invoke('notes', any())).called(1);
  });
  test('returns server errors to the agent', () async {
    final repository = _Repository();
    when(() => repository.tools).thenReturn(tools);
    when(
      () => repository.invoke('notes', any()),
    ).thenReturn(
      McpInvocation(Future.value(const McpFailed('missing')), () {}),
    );
    final job = await McpUseCase(repository).respond(call, permit);
    expect((await job.settled as JobFailed).message, 'missing');
  });
}
