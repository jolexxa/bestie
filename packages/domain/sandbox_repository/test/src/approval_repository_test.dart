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
