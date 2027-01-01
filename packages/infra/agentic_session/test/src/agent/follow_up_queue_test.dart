import 'package:agentic_session/src/agent/follow_up_queue.dart';
import 'package:conversation_protocol/conversation_protocol.dart';
import 'package:test/test.dart';

void main() {
  JobReportFollowUp report(String callId) => JobReportFollowUp(
    DeliveredJobReport(
      identity: ToolCallIdentity(
        conversationId: 'conversation',
        agentId: 'agent',
        responseId: 'r',
        callId: callId,
      ),
      toolName: 'shell',
      succeeded: true,
      body: 'done',
    ),
  );

  AgentMessageFollowUp message(String from) => AgentMessageFollowUp(
    AgentMessage(
      from: from,
      name: const AgentName('SUB'),
      body: const TextBody('hi'),
    ),
  );

  late FollowUpQueue queue;

  setUp(() => queue = FollowUpQueue());

  tearDown(() => queue.dispose());

  test('starts empty', () {
    expect(queue.isEmpty, isTrue);
    expect(queue.state, FollowUpQueueState.empty);
  });

  test('keeps follow-ups in arrival order beside the draft', () {
    queue
      ..appendDraft('hey')
      ..add(report('a'))
      ..add(message('m'))
      ..add(report('b'));

    expect(
      queue.state,
      FollowUpQueueState(
        waiting: [report('a'), message('m'), report('b')],
        drafts: const [UserDraft('hey')],
      ),
    );
    expect(queue.isEmpty, isFalse);
  });

  test('joins a second draft onto the first on its own line', () {
    queue
      ..appendDraft('one')
      ..appendDraft('two');

    expect(queue.state.draft, 'one\ntwo');
  });

  test('mixed drafts preserve their origin and edit as plain text', () {
    queue
      ..appendDraft('typed')
      ..appendDraft('a pause', origin: MessageOrigin.spoken)
      ..appendDraft('then more', origin: MessageOrigin.spoken)
      ..appendDraft('a correction')
      ..add(message('m'))
      ..discard(['unrelated']);
    expect(queue.state.drafts, const [
      UserDraft('typed'),
      UserDraft('a pause\nthen more', origin: MessageOrigin.spoken),
      UserDraft('a correction'),
    ]);
    expect(queue.takeDraft(), 'typed\na pause\nthen more\na correction');
    expect(queue.state.drafts, isEmpty);
    expect(queue.state.senders, ['m']);
  });

  test('hands the draft back and keeps the follow-ups', () {
    queue
      ..add(report('a'))
      ..appendDraft('edit me');

    expect(queue.takeDraft(), 'edit me');
    expect(queue.state, FollowUpQueueState(waiting: [report('a')]));
    expect(queue.takeDraft(), isNull);
  });

  test('successful admission retires only the reserved batch', () {
    queue
      ..add(report('a'))
      ..appendDraft('go');

    final batch = queue.reserve();

    expect(
      batch,
      FollowUpQueueState(
        waiting: [report('a')],
        drafts: const [UserDraft('go')],
      ),
    );
    expect(queue.state, batch);
    expect(queue.takeDraft(), isNull);
    queue
      ..appendDraft('after')
      ..add(report('b'))
      ..settle(batch, admitted: true);
    expect(queue.state.draft, 'after');
    expect(queue.state.waiting, [report('b')]);
  });

  test('drops what discarded sources send, waiting or arriving later', () {
    queue
      ..add(report('a'))
      ..add(message('a'))
      ..add(report('b'))
      ..appendDraft('still here')
      ..discard(['a', 'c'])
      ..add(report('c'))
      ..add(message('c'))
      ..add(message('d'));

    expect(queue.state.waiting, [report('b'), message('d')]);
    expect(queue.state.draft, 'still here');
  });

  test('keeps discarded sources in mind across an admission', () {
    queue
      ..discard(['a'])
      ..settle(queue.reserve(), admitted: true)
      ..add(report('a'));

    expect(queue.isEmpty, isTrue);
    queue.acceptSource('a');
    expect(queue.add(report('a')), isTrue);
    expect(queue.state.waiting, [report('a')]);
  });

  test('release retains order without reviving a withdrawn notice', () {
    queue
      ..appendDraft('one')
      ..add(report('a'));
    final batch = queue.reserve();
    queue
      ..appendDraft('two')
      ..discard(['a'])
      ..add(report('b'));
    expect(queue.takeDraft(), 'two');
    queue
      ..appendDraft('three')
      ..settle(batch, admitted: false);
    expect(queue.state.waiting, [report('b')]);
    expect(queue.state.draft, 'one\nthree');
  });

  test('a late acknowledgement cannot retire the next reservation', () {
    queue.appendDraft('first');
    final first = queue.reserve();
    queue
      ..clear()
      ..appendDraft('second');
    final second = queue.reserve();
    queue.settle(first, admitted: true);
    expect(queue.state.draft, 'second');
    queue.settle(second, admitted: true);
    expect(queue.state.isEmpty, isTrue);
  });

  test('only still-selected arrivals can wake a waiting agent', () {
    final first = report('a');
    final second = report('b');
    queue.project({'a': first});
    expect(queue.canWake, isFalse);
    queue.project({'a': first, 'b': second}, waitingBefore: {'a'});
    expect(queue.canWake, isTrue);
    queue.project({'a': first});
    expect(queue.canWake, isFalse);
    expect(queue.state.waiting, [first]);
  });

  test('forgets discarded sources when cleared', () {
    queue
      ..discard(['a'])
      ..clear()
      ..add(report('a'));

    expect(queue.state.waiting, hasLength(1));
  });

  test('publishes each change', () async {
    final states = <FollowUpQueueState>[];
    final subscription = queue.stream.listen(states.add);

    queue
      ..appendDraft('a')
      ..clear();
    await Future<void>.delayed(Duration.zero);
    await subscription.cancel();

    expect(states, [
      FollowUpQueueState(waiting: const [], drafts: const [UserDraft('a')]),
      FollowUpQueueState.empty,
    ]);
    expect(states.first.toString(), contains('a'));
  });
}
