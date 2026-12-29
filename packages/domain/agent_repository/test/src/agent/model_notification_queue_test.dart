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
    queue = ModelNotificationQueue();
    accepted = [];
    context = queue.openTurn(isCurrent: () => true, onAccepted: accepted.add);
  });

  test('keeps the latest update per source in delivery order', () {
    queue
      ..post(key: 'a', text: 'old')
      ..post(key: 'b', text: 'second')
      ..post(key: 'a', text: 'new')
      ..post(key: 'c', text: 'later');
    final offered = context.pending;
    queue.post(key: 'a', text: ' new ');
    expect(context.pending, offered);
    context.accept(offered);
    expect(accepted.map((entry) => entry.text), ['second', 'new', 'later']);
    expect(context.pending, isEmpty);
  });

  test('admitting an older version keeps its replacement pending', () {
    queue.post(key: 'a', text: 'preparing');
    final offered = context.pending;
    queue.post(key: 'a', text: 'ready');
    final frozen = offered.single.copyWith(
      blocks: List.of(offered.single.blocks),
    );
    context.accept([frozen, frozen]);
    expect(accepted.single.text, 'preparing');
    expect(accepted.single.transcriptEntry, frozen);
    expect(context.pending.single.id, isNot(frozen.id));
    context.accept(context.pending);
    expect(accepted.last.text, 'ready');
  });

  test('only acknowledges offered ids and preserves unaccepted entries', () {
    queue
      ..post(key: 'a', text: 'first')
      ..post(key: 'b', text: 'second');
    final offered = context.pending;
    context.accept([
      offered.first.copyWith(id: TranscriptEntryId.v7()),
      offered.last,
    ]);
    expect(accepted.single.text, 'second');
    expect(context.pending.single, offered.first);
  });

  test('offers every pending source in one submission', () {
    final updates = List.generate(32, (index) => 'update $index');
    for (final update in updates) {
      queue.post(key: update, text: update);
    }
    context.accept(context.pending);
    expect(accepted.map((entry) => entry.text), updates);
    expect(context.pending, isEmpty);
  });

  test('preserves long updates and ignores blanks', () {
    final now = DateTime.utc(2026);
    withClock(Clock.fixed(now), () {
      queue
        ..post(key: 'a', text: '   ')
        ..post(key: 'b', text: '🌳' * 300);
    });
    context.accept(context.pending);
    expect(accepted.single.timestamp, now);
    expect(accepted.single.text, '🌳' * 300);
  });
}
