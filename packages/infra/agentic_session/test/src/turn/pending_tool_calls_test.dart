import 'dart:async';

import 'package:agentic_session/src/turn/pending_tool_calls.dart';
import 'package:conversation_protocol/conversation_protocol.dart';
import 'package:path/path.dart' as p;
import 'package:test/test.dart';
import 'package:tool_protocol/tool_protocol.dart';

const _definition = ToolDefinition(
  name: 'search',
  description: 'Searches.',
  parameters: {},
  onProgress: 'Searching',
  onSuccess: 'Searched',
  onError: 'Search failed',
);

void main() {
  late StreamController<ToolCallRequest> requests;
  late PendingToolCalls pending;

  setUp(() {
    requests = StreamController<ToolCallRequest>.broadcast();
    pending = PendingToolCalls(
      requests: requests.sink,
      layout: ConversationLayout(
        conversationsDir: '/conversations',
        path: p.posix,
      ),
      conversationId: 'conversation',
      agentId: 'agent',
    );
  });

  tearDown(() async {
    pending.dispose();
    await requests.close();
  });

  test(
    'forwards an offered call with its conversation and agent address',
    () async {
      const call = ToolCallDefault(
        id: 'call',
        name: 'search',
        arguments: {},
      );
      final next = requests.stream.first;

      pending.start(
        call,
        responseId: 'response',
        definitions: ToolDefinitions([_definition]),
        maxOutputChars: 4000,
      );

      final request = await next;
      final progress = pending.progress.first;
      request.report(const JobProgress('reading'));
      expect((await progress).callId, call.id);
      expect(request.call, call);
      expect(request.conversationId, 'conversation');
      expect(request.agentId, 'agent');
      expect(request.identity.responseId, 'response');
      expect(
        request.outputPath,
        '/conversations/conversation/agents/agent/response/tools/call/output',
      );
      request.settle(
        const ToolCallSucceeded(
          callId: 'call',
          toolName: 'search',
          content: 'ok',
        ),
        readableBytes: 2,
      );
      expect((await pending.answer(call.id)).modelText, 'ok');
      expect((await pending.join([call])).single.modelText, 'ok');
      expect(pending.artifact(call.id)!.outputPath, request.outputPath);
      expect(pending.artifact(call.id)!.readableBytes, 2);
      pending.reset();
      expect(pending.artifact(call.id), isNull);
    },
  );

  test(
    'stale cleanup leaves a replacement with the same id cancellable',
    () async {
      const call = ToolCallDefault(id: 'call', name: 'search', arguments: {});
      final next = requests.stream.first;
      pending.start(
        call,
        responseId: 'response',
        definitions: ToolDefinitions([_definition]),
        maxOutputChars: 4000,
      );
      final old = await next;
      final replacement = requests.stream.first;
      pending
        ..abortTurn()
        ..reset()
        ..start(
          call,
          responseId: 'next-response',
          definitions: ToolDefinitions([_definition]),
          maxOutputChars: 4000,
        );
      final current = await replacement;
      expect(current.outputPath, isNot(old.outputPath));
      expect(pending.owns(old), isFalse);
      expect(pending.owns(current), isTrue);
      pending.abortTurn();
      expect(await current.response, isA<ToolCallCanceled>());
    },
  );

  test('locally fails a call that was never offered', () async {
    const call = ToolCallDefault(id: 'call', name: 'unknown', arguments: {});

    pending.start(
      call,
      responseId: 'response',
      definitions: ToolDefinitions([_definition]),
      maxOutputChars: 4000,
    );

    final response = (await pending.join([call])).single as ToolCallFailed;
    expect(response.message, contains('Unrecognized tool'));
  });

  test('cancels an unanswered request when the turn is abandoned', () async {
    const call = ToolCallDefault(id: 'call', name: 'search', arguments: {});
    final next = requests.stream.first;
    pending.start(
      call,
      responseId: 'response',
      definitions: ToolDefinitions([_definition]),
      maxOutputChars: 4000,
    );
    final request = await next;

    pending.abortTurn();

    expect(await request.response, isA<ToolCallCanceled>());
  });

  test('leaves a call that already moved to the background alone', () async {
    const call = ToolCallDefault(id: 'call', name: 'search', arguments: {});
    final next = requests.stream.first;
    pending.start(
      call,
      responseId: 'response',
      definitions: ToolDefinitions([_definition]),
      maxOutputChars: 4000,
    );
    final request = await next;
    request.settle(
      const ToolCallInBackground(
        callId: 'call',
        toolName: 'search',
        content: 'working',
      ),
    );
    await pending.join([call]);

    pending.abortTurn();

    expect(await request.response, isA<ToolCallInBackground>());
  });

  test(
    'abandons a join when its owning turn settles first',
    () async {
      const call = ToolCallDefault(id: 'call', name: 'search', arguments: {});
      final next = requests.stream.first;
      final aborted = Completer<void>();
      pending.start(
        call,
        responseId: 'response',
        definitions: ToolDefinitions([_definition]),
        maxOutputChars: 4000,
      );
      await next;

      final joined = pending.join([call], aborted: aborted.future);
      aborted.complete();

      expect(await joined, isEmpty);
      pending.abortTurn();
    },
  );
}
