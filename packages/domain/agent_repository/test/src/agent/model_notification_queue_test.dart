import 'package:agent_repository/src/agent/model_notification_queue.dart';
import 'package:agent_runtime_protocol/agent_runtime_protocol.dart';
import 'package:clock/clock.dart';
import 'package:conversation_protocol/conversation_protocol.dart';
import 'package:test/test.dart';

void main() {
  late ModelNotificationQueue queue;
  late List<ModelNotificationEntry> accepted;
  late SubmissionContext context;

  setUp(() {
    queue = ModelNotificationQueue(const {});
    accepted = [];
    context = queue.openTurn(isCurrent: () => true, onAccepted: accepted.add);
  });

  test('only admitted status is remembered between ordinary submissions', () {
    var status = 'preparing';
    final queue = ModelNotificationQueue({'sandbox': () => status});
    SubmissionContext turn() =>
        queue.openTurn(isCurrent: () => true, onAccepted: accepted.add);
    final first = turn();
    final deferred = first.pending(const []);
    final next = turn();
    expect(next.pending(const []), deferred);
    status = 'ready';
    next.accept(deferred);
    expect(accepted.single.text, 'preparing');
    final ready = next.pending([deferred.single.id]);
    next.accept(ready);
    final visible = [ready.single.id];
    expect(accepted.last.text, 'ready');
    expect(turn().pending(visible), isEmpty);
    status = 'disabled';
    expect(next.pending(visible), hasLength(1));
    status = 'ready';
    expect(next.pending(visible), isEmpty);
    status = '  ';
    expect(next.pending(visible), isEmpty);
  });

  test('only refreshes status that fell outside the compacted window', () {
    final queue = ModelNotificationQueue({
      'sandbox': () => 'ready',
      'other': () => 'unchanged',
    });
    final context = queue.openTurn(
      isCurrent: () => true,
      onAccepted: accepted.add,
    );
    final original = context.pending(const []);
    context.accept(original);
    queue.post(key: 'job', text: 'one-off');
    final retained = [TranscriptEntryId.v7(), original.first.id];
    final after = context.pending(retained);
    expect(after, hasLength(2));
    context.accept(after);
    expect(accepted.skip(2).map((entry) => entry.text), [
      'one-off',
      'unchanged',
    ]);
    expect(context.pending([...retained, after.last.id]), isEmpty);
  });

  test('keeps the latest update per source in delivery order', () {
    queue
      ..post(key: 'a', text: 'old')
      ..post(key: 'b', text: 'second')
      ..post(key: 'a', text: 'new')
      ..post(key: 'c', text: 'later');
    final offered = context.pending(const []);
    queue.post(key: 'a', text: ' new ');
    expect(context.pending(const []), offered);
    context.accept(offered);
    expect(accepted.map((entry) => entry.text), ['second', 'new', 'later']);
    expect(context.pending(const []), isEmpty);
  });

  test('admitting an older version keeps its replacement pending', () {
    queue.post(key: 'a', text: 'preparing');
    final offered = context.pending(const []);
    queue.post(key: 'a', text: 'ready');
    final frozen = offered.single.copyWith(
      blocks: List.of(offered.single.blocks),
    );
    context.accept([frozen, frozen]);
    expect(accepted.single.text, 'preparing');
    expect(accepted.single.transcriptEntry, frozen);
    expect(context.pending(const []).single.id, isNot(frozen.id));
    context.accept(context.pending(const []));
    expect(accepted.last.text, 'ready');
  });

  test('only acknowledges offered ids and preserves unaccepted entries', () {
    queue
      ..post(key: 'a', text: 'first')
      ..post(key: 'b', text: 'second');
    final offered = context.pending(const []);
    context.accept([
      offered.first.copyWith(id: TranscriptEntryId.v7()),
      offered.last,
    ]);
    expect(accepted.single.text, 'second');
    expect(context.pending(const []).single, offered.first);
  });

  test('offers every pending source in one submission', () {
    final updates = List.generate(32, (index) => 'update $index');
    for (final update in updates) {
      queue.post(key: update, text: update);
    }
    context.accept(context.pending(const []));
    expect(accepted.map((entry) => entry.text), updates);
    expect(context.pending(const []), isEmpty);
  });

  test('preserves long updates and ignores blanks', () {
    final now = DateTime.utc(2026);
    withClock(Clock.fixed(now), () {
      queue
        ..post(key: 'a', text: '   ')
        ..post(key: 'b', text: '🌳' * 300);
    });
    context.accept(context.pending(const []));
    expect(accepted.single.timestamp, now);
    expect(accepted.single.text, '🌳' * 300);
  });
}
