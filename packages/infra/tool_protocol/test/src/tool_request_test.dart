import 'package:clock/clock.dart';
import 'package:test/test.dart';
import 'package:tool_protocol/tool_protocol.dart';

const _call = ToolCallDefault(id: 'call', name: 'read', arguments: {});
const _definition = ToolDefinition(
  name: 'read',
  description: 'Reads.',
  parameters: {},
  onProgress: 'Reading',
  onSuccess: 'Read',
  onError: 'Failed',
);

ToolCallRequest request() => ToolCallRequest(
  _call,
  definition: _definition,
  identity: const ToolCallIdentity(
    conversationId: 'conversation',
    agentId: 'agent',
    responseId: 'r',
    callId: 'call',
  ),
  outputPath: 'conversations/conversation/agent/tools/call',
  maxOutputChars: 4000,
);

void main() {
  test('progress stops at the first settlement', () async {
    final request = ToolCallRequest(
      _call,
      definition: _definition,
      identity: const ToolCallIdentity(
        conversationId: 'c',
        agentId: 'a',
        responseId: 'r',
        callId: 'call',
      ),
      outputPath: 'x',
      maxOutputChars: 10,
    );
    final delivered = request.progress.toList();
    request
      ..report(const JobProgress('reading', completed: 1, total: 2))
      ..settle(
        const ToolCallCanceled(
          callId: 'call',
          toolName: 'read',
          message: 'stop',
        ),
      )
      ..report(const JobProgress('late'));
    final updates = await delivered;
    expect(updates.single.label, 'reading');
    expect(updates.single.fraction, 0.5);
    expect(const JobProgress('queued').fraction, isNull);
    expect(const JobProgress('unknown', total: 0).fraction, isNull);
  });
  test('carries the call and its addressing context', () {
    final value = request();

    expect(value.isSettled, isFalse);
    expect(value.call, _call);
    expect(value.conversationId, 'conversation');
    expect(value.agentId, 'agent');
  });

  test(
    'evidence and response distinguish otherwise equal public references',
    () {
      ToolOutput output(
        String response, {
        int bytes = 5,
        String evidence = 'receipt',
      }) => ToolOutput(
        identity: ToolCallIdentity(
          conversationId: 'saved',
          agentId: 'agent',
          responseId: response,
          callId: 'call',
        ),
        toolName: 'bash',
        evidenceId: evidence,
        readableBytes: bytes,
      );
      final original = output('first');
      final references = {
        original,
        output('first'),
        output('second'),
        output('first', bytes: 4),
        output('first', evidence: 'other'),
      };
      expect(references, hasLength(4));
      expect(references, contains(output('first')));
    },
  );

  test('measures elapsed time from its creation, including queueing', () {
    var now = DateTime.utc(2026, 1, 1, 12);
    final value = withClock(Clock(() => now), request);

    now = now.add(const Duration(milliseconds: 250));
    withClock(Clock(() => now), () => expect(value.elapsedMs, 250));
  });

  test('the first terminal response wins', () async {
    final value = request()
      ..settle(
        const ToolCallSucceeded(
          callId: 'call',
          toolName: 'read',
          content: 'first',
        ),
        readableBytes: 4,
      )
      ..settle(
        const ToolCallFailed(
          callId: 'call',
          toolName: 'read',
          message: 'late',
        ),
        readableBytes: 12,
      );

    expect(value.isSettled, isTrue);
    expect(value.readableBytes, 4);
    expect((await value.response as ToolCallSucceeded).content, 'first');
  });
}
