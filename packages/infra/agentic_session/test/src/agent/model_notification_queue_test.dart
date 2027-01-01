import 'package:agent_runtime_protocol/agent_runtime_protocol.dart';
import 'package:agentic_session/agentic_session.dart';
import 'package:clock/clock.dart';
import 'package:test/test.dart';

void main() {
  late ModelNotificationQueue queue;
  setUp(() => queue = ModelNotificationQueue());

  test('only admitted status is remembered between ordinary submissions', () {
    var version = 0;
    void publish(String? text) =>
        queue.update(ModelContextUpdate('sandbox', ++version, text));
    publish('preparing');
    final deferred = queue.pending(const []);
    queue.withdrawOffer();
    expect(queue.pending(const []), deferred);
    publish('ready');
    expect(queue.accept(deferred).single.text, 'preparing');
    final ready = queue.pending([deferred.single.id]);
    expect(queue.accept(ready).single.text, 'ready');
    final visible = [ready.single.id];
    expect(queue.pending(visible), isEmpty);
    publish('disabled');
    expect(queue.pending(visible), hasLength(1));
    publish('ready');
    expect(queue.pending(visible), isEmpty);
    publish(null);
    expect(queue.pending(visible), isEmpty);
  });

  test(
    'a withdrawal invalidates generation and its required-only fallback',
    () {
      queue.update(const ModelContextUpdate('permission', 1, 'allowed'));
      final offered = queue.pending(const []);
      expect(queue.isCurrent(offered), isTrue);
      expect(queue.isCurrent(const []), isTrue);
      queue.update(const ModelContextUpdate('permission', 2, null));
      expect(queue.isCurrent(offered), isFalse);
      expect(queue.isCurrent(const []), isFalse);
      expect(queue.pending(const []), isEmpty);
      expect(queue.isCurrent(offered), isFalse);
      expect(queue.isCurrent(const []), isTrue);
    },
  );

  test('a stale acceptance cannot consume a reissued observation', () {
    queue.update(const ModelContextUpdate('sandbox', 1, 'ready'));
    final first = queue.pending(const []);
    queue
      ..update(const ModelContextUpdate('sandbox', 2, null))
      ..update(const ModelContextUpdate('sandbox', 3, 'ready'))
      ..accept(first);
    final next = queue.pending([first.single.id]);
    expect(next.single.id, isNot(first.single.id));
    queue.accept(next);
    expect(queue.pending([next.single.id]), isEmpty);
  });

  test('only refreshes status that fell outside the compacted window', () {
    queue
      ..update(const ModelContextUpdate('sandbox', 1, 'ready'))
      ..update(const ModelContextUpdate('other', 1, 'unchanged'));
    final original = queue.pending(const []);
    queue
      ..accept(original)
      ..post(key: 'job', text: 'one-off');
    final retained = [TranscriptEntryId.v7(), original.first.id];
    final after = queue.pending(retained);
    expect(after, hasLength(2));
    final accepted = queue.accept(after);
    expect(accepted.map((entry) => entry.text), [
      'one-off',
      'unchanged',
    ]);
    expect(queue.pending([...retained, after.last.id]), isEmpty);
  });

  test('keeps the latest update per source in delivery order', () {
    queue
      ..post(key: 'a', text: 'old')
      ..post(key: 'b', text: 'second')
      ..post(key: 'a', text: 'new')
      ..post(key: 'c', text: 'later');
    final offered = queue.pending(const []);
    queue.post(key: 'a', text: ' new ');
    expect(queue.pending(const []), offered);
    final accepted = queue.accept(offered);
    expect(accepted.map((entry) => entry.text), ['second', 'new', 'later']);
    expect(queue.pending(const []), isEmpty);
  });

  test('admitting an older version keeps its replacement pending', () {
    queue.post(key: 'a', text: 'preparing');
    final offered = queue.pending(const []);
    queue.post(key: 'a', text: 'ready');
    final frozen = offered.single.copyWith(
      blocks: List.of(offered.single.blocks),
    );
    final accepted = queue.accept([frozen, frozen]);
    expect(accepted.single.text, 'preparing');
    expect(accepted.single.transcriptEntry, frozen);
    expect(queue.pending(const []).single.id, isNot(frozen.id));
    expect(queue.accept(queue.pending(const [])).single.text, 'ready');
  });

  test('only acknowledges offered ids and preserves unaccepted entries', () {
    queue
      ..post(key: 'a', text: 'first')
      ..post(key: 'b', text: 'second');
    final offered = queue.pending(const []);
    final accepted = queue.accept([
      offered.first.copyWith(id: TranscriptEntryId.v7()),
      offered.last,
    ]);
    expect(accepted.single.text, 'second');
    expect(queue.pending(const []).single, offered.first);
  });

  test('offers every pending source in one submission', () {
    final updates = List.generate(32, (index) => 'update $index');
    for (final update in updates) {
      queue.post(key: update, text: update);
    }
    final accepted = queue.accept(queue.pending(const []));
    expect(accepted.map((entry) => entry.text), updates);
    expect(queue.pending(const []), isEmpty);
  });

  test('preserves long updates and ignores blanks', () {
    final now = DateTime.utc(2026);
    withClock(Clock.fixed(now), () {
      queue
        ..post(key: 'a', text: '   ')
        ..post(key: 'b', text: '🌳' * 300);
    });
    final accepted = queue.accept(queue.pending(const []));
    expect(accepted.single.timestamp, now);
    expect(accepted.single.text, '🌳' * 300);
  });
}
