import 'dart:async';

import 'package:mocktail/mocktail.dart';
import 'package:sandbox_repository/sandbox_repository.dart';
import 'package:test/test.dart';
import 'package:tool_protocol/tool_protocol.dart';

class _Dispatch extends Mock implements ToolDispatch {}

FilesystemApproval _request(String id) => FilesystemApproval(
  id: id,
  path: '/home/cow/$id',
  shownPath: '~/$id',
  reason: 'because',
  identity: ToolCallIdentity(
    conversationId: 'session',
    agentId: 'primary',
    responseId: 'response',
    callId: id,
  ),
);

void main() {
  late ApprovalRepository queue;

  setUp(() => queue = ApprovalRepository());

  tearDown(() => queue.dispose());

  test(
    'an obsolete answer is withdrawn when its registration expires',
    () async {
      final dispatch = _Dispatch();
      final ask = _request('call');
      expect(ask.agentId, 'primary');
      expect(ask.callId, 'call');
      final pending = queue.enqueue(ask, dispatch: dispatch);
      when(() => dispatch.current).thenReturn(false);
      expect(queue.answer(ask.id, allow: false), isNull);
      expect(await pending, ApprovalAnswer.withdrawn);
    },
  );

  test('a second session cannot settle an identical tool call', () async {
    final other = ApprovalRepository();
    addTearDown(other.dispose);
    final id = queue.nextId();
    final first = queue.enqueue(_request(id));
    final command = CommandApproval(
      id: queue.nextId(),
      identity: const ToolCallIdentity(
        conversationId: 'session',
        agentId: 'agent',
        responseId: 'response',
        callId: 'c',
      ),
      reason: 'test',
      command: 'test',
      directory: '/work',
      exclusiveGpu: false,
    );
    final second = queue.enqueue(command);
    queue
      ..answer(other.nextId(), allow: true)
      ..answer(command.id, allow: true);
    expect(queue.head.value?.id, id);
    queue.withdraw(id);
    expect(await first, ApprovalAnswer.withdrawn);
    queue.unavailable(command.id);
    expect(await second, ApprovalAnswer.unavailable);
  });

  test(
    'policy changes withdraw commands and preserve ordered file asks',
    () async {
      final first = queue.enqueue(_request('write'));
      expect(await queue.enqueue(_request('write')), ApprovalAnswer.withdrawn);
      const command = CommandApproval(
        id: 'once',
        identity: ToolCallIdentity(
          conversationId: 'session',
          agentId: 'child',
          responseId: 'response',
          callId: 'c',
        ),
        reason: 'test',
        command: 'first\nsecond',
        directory: '/work',
        exclusiveGpu: true,
      );
      final second = queue.enqueue(command);
      const read = FilesystemApproval(
        id: 'read',
        identity: ToolCallIdentity(
          conversationId: 'session',
          agentId: 'primary',
          responseId: 'response',
          callId: 'read',
        ),
        reason: 'test',
        path: '/one',
        shownPath: '/one',
        mode: AccessMode.read,
        kind: TargetKind.file,
      );
      final last = queue.enqueue(read);
      queue.withdrawCommands();
      expect(await second, ApprovalAnswer.withdrawn);
      expect(command.prompt, contains('GPU'));
      expect(command.prompt, contains('first\nsecond'));
      expect(read.rights, contains('only the file'));
      expect(_request('x').rights, contains('write'));
      queue.answer('write', allow: false);
      expect(await first, ApprovalAnswer.declined);
      expect(queue.head.value, read);
      queue.withdrawAll();
      expect(await last, ApprovalAnswer.withdrawn);
      expect(
        approvalText('a\x1b\nb\u202e'),
        r'a\u001b'
        '\n'
        r'b\u202e',
      );
    },
  );

  test(
    'withdrawal wakes a suspended authorization without waiting on checkout',
    () async {
      final dispatch = _Dispatch();
      final checkout = Completer<void>();
      when(() => dispatch.current).thenReturn(true);
      when(() => dispatch.resumed).thenAnswer((_) => checkout.future);
      final answer = queue.enqueue(_request('a'), dispatch: dispatch);
      queue.answer('a', allow: true);
      expect(await answer, ApprovalAnswer.allowed);
      final grant = queue.authorization('a')!;
      final resumed = grant.resumed;
      queue.withdrawAll();
      await resumed;
      expect(grant.current, isFalse);
      expect(checkout.isCompleted, isFalse);
    },
  );

  test('a grant stays revocable after the prompt closes', () async {
    final ask = queue.enqueue(_request('a'));
    queue.answer('a', allow: true);
    expect(await ask, ApprovalAnswer.allowed);
    expect(queue.head.value, isNull);
    final grant = queue.authorization('a')!;
    expect(grant.current, isTrue);
    await grant.resumed;
    queue.withdraw('a');
    expect(grant.current, isFalse);
    expect(queue.authorization('a'), isNull);
  });

  test('a no withdraws duplicate prompts for that path and mode', () async {
    final ask = queue.enqueue(_request('a'));
    final duplicate = _request('a');
    final other = queue.enqueue(
      FilesystemApproval(
        id: 'b',
        identity: duplicate.identity,
        reason: 'different reason',
        path: duplicate.path,
        shownPath: duplicate.shownPath,
      ),
    );
    queue.answer('a', allow: false);
    expect(await ask, ApprovalAnswer.declined);
    expect(await other, ApprovalAnswer.withdrawn);
    expect(queue.head.value, isNull);
  });

  test('opens empty', () {
    expect(queue.head.value, isNull);
    expect(queue.head, emits(isNull));
  });

  test('shows the first ask until it is answered, then the next', () async {
    final seen = <String?>[];
    final sub = queue.head.map((request) => request?.id).listen(seen.add);

    final first = queue.enqueue(_request('a'));
    final second = queue.enqueue(_request('b'));
    expect(queue.head.value?.id, 'a');

    queue.answer('a', allow: true);
    expect(queue.head.value?.id, 'b');
    queue.answer('b', allow: false);
    expect(queue.head.value, isNull);

    expect(await first, ApprovalAnswer.allowed);
    expect(await second, ApprovalAnswer.declined);
    await pumpEventQueue();
    expect(seen, [null, 'a', 'b', null]);
    await sub.cancel();
  });

  test('withdrawing an ask answers it as withdrawn', () async {
    final pending = queue.enqueue(_request('a'));

    queue.withdraw('a');

    expect(await pending, ApprovalAnswer.withdrawn);
    expect(queue.head.value, isNull);
  });

  test('withdrawing an ask behind the head leaves the head showing', () async {
    final first = queue.enqueue(_request('a'));
    final second = queue.enqueue(_request('b'));

    queue.withdraw('b');

    expect(queue.head.value?.id, 'a');
    expect(await second, ApprovalAnswer.withdrawn);
    queue.answer('a', allow: true);
    expect(await first, ApprovalAnswer.allowed);
  });

  test('ignores an answer to an ask no longer waiting', () {
    queue
      ..answer('missing', allow: true)
      ..withdraw('missing');

    expect(queue.head.value, isNull);
  });
}
