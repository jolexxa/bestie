import 'package:sandbox_repository/sandbox_repository.dart';
import 'package:test/test.dart';

FilesystemApproval _request(String id) => FilesystemApproval(
  id: id,
  path: '/home/cow/$id',
  shownPath: '~/$id',
  reason: 'because',
  agentId: 'primary',
);

void main() {
  late ApprovalRepository queue;

  setUp(() => queue = ApprovalRepository());

  tearDown(() => queue.dispose());

  test('a second session cannot settle an identical tool call', () async {
    final other = ApprovalRepository();
    addTearDown(other.dispose);
    final id = queue.nextId();
    final first = queue.enqueue(_request(id));
    final command = CommandApproval(
      id: queue.nextId(),
      agentId: 'agent',
      reason: 'test',
      callId: 'c',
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
        agentId: 'child',
        callId: 'c',
        reason: 'test',
        command: 'first\nsecond',
        directory: '/work',
        exclusiveGpu: true,
      );
      final second = queue.enqueue(command);
      const read = FilesystemApproval(
        id: 'read',
        agentId: 'primary',
        reason: 'test',
        path: '/one',
        shownPath: '/one',
        mode: AccessMode.read,
        kind: TargetKind.file,
      );
      final last = queue.enqueue(read);
      final generation = queue.generation;
      queue.withdrawCommands();
      expect(await second, ApprovalAnswer.withdrawn);
      expect(queue.generation, generation);
      expect(command.prompt, contains('GPU'));
      expect(command.prompt, contains('first\nsecond'));
      expect(read.rights, contains('only the file'));
      expect(_request('x').rights, contains('write'));
      queue.answer('write', allow: false);
      expect(await first, ApprovalAnswer.declined);
      expect(queue.head.value, read);
      queue.withdrawAll();
      expect(await last, ApprovalAnswer.withdrawn);
      expect(queue.generation, greaterThan(generation));
      expect(
        approvalText('a\x1b\nb\u202e'),
        r'a\u001b'
        '\n'
        r'b\u202e',
      );
    },
  );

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
