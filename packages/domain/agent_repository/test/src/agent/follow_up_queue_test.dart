import 'package:agent_repository/src/agent/follow_up_queue.dart';
import 'package:conversation_protocol/conversation_protocol.dart';
import 'package:test/test.dart';

void main() {
  DeliveredJobReport report(String callId) => DeliveredJobReport(
    callId: callId,
    toolName: 'subagent',
    succeeded: true,
    body: 'done',
    outstanding: 0,
  );

  late FollowUpQueue queue;

  setUp(() => queue = FollowUpQueue());

  tearDown(() => queue.dispose());

  test('starts empty', () {
    expect(queue.isEmpty, isTrue);
    expect(queue.state, FollowUpQueueState.empty);
  });

  test('keeps reports in arrival order beside the draft', () {
    queue
      ..appendDraft('hey')
      ..addReport(report('a'))
      ..addReport(report('b'));

    expect(
      queue.state,
      FollowUpQueueState(reports: [report('a'), report('b')], draft: 'hey'),
    );
    expect(queue.isEmpty, isFalse);
  });

  test('joins a second draft onto the first on its own line', () {
    queue
      ..appendDraft('one')
      ..appendDraft('two');

    expect(queue.state.draft, 'one\ntwo');
  });

  test('hands the draft back and keeps the reports', () {
    queue
      ..addReport(report('a'))
      ..appendDraft('edit me');

    expect(queue.takeDraft(), 'edit me');
    expect(queue.state, FollowUpQueueState(reports: [report('a')]));
    expect(queue.takeDraft(), isNull);
  });

  test('drains everything at once', () {
    queue
      ..addReport(report('a'))
      ..appendDraft('go');

    final batch = queue.drain();

    expect(batch, FollowUpQueueState(reports: [report('a')], draft: 'go'));
    expect(queue.isEmpty, isTrue);
    expect(queue.drain(), FollowUpQueueState.empty);
  });

  test('drops the reports of discarded calls, waiting or arriving later', () {
    queue
      ..addReport(report('a'))
      ..addReport(report('b'))
      ..appendDraft('still here')
      ..discard(['a', 'c'])
      ..addReport(report('c'))
      ..addReport(report('d'));

    expect(queue.state.reports.map((report) => report.callId), ['b', 'd']);
    expect(queue.state.draft, 'still here');
  });

  test('keeps discarded calls in mind across a drain', () {
    queue
      ..discard(['a'])
      ..drain()
      ..addReport(report('a'));

    expect(queue.isEmpty, isTrue);
  });

  test('forgets discarded calls when cleared', () {
    queue
      ..discard(['a'])
      ..clear()
      ..addReport(report('a'));

    expect(queue.state.reports, hasLength(1));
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
      const FollowUpQueueState(reports: [], draft: 'a'),
      FollowUpQueueState.empty,
    ]);
    expect(states.first.toString(), contains('a'));
  });
}
