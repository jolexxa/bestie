import 'dart:async';

import 'package:agentic_session/agentic_session.dart';
import 'package:conversation_protocol/conversation_protocol.dart';
import 'package:mocktail/mocktail.dart';
import 'package:test/test.dart';

class _Store extends Mock implements ConversationStore {}

void main() {
  final root = SessionRevision(
    id: 'root',
    version: 0,
    primaryId: 'primary',
    operations: [],
  );
  final now = DateTime.utc(2027);
  final session = SessionIdentity(
    id: 'session',
    workingDirectory: '/work',
    createdAt: now,
  );
  final input = PositionChanged(
    id: 'input',
    agentId: 'primary',
    previousId: null,
    responseId: 'r',
    admission: Admission(preRevisionId: 'root', userEntryId: 'i'),
    entries: const [HistoryEntry(id: 'i', parentId: null)],
  );
  final message = NoticeEntry(id: 'i', timestamp: now, text: 'prompt');
  late _Store store;
  late SessionWriter writer;
  late List<SessionChange> writes;
  setUpAll(() {
    registerFallbackValue(
      SessionChange(session: session, revision: root, updatedAt: now),
    );
  });
  setUp(() {
    store = _Store();
    writes = [];
    writer = SessionWriter(
      store,
      SessionRestored(
        session: session,
        revision: root,
        draft: null,
        entries: {},
        updatedAt: now,
      ),
    );
    when(() => store.commit(any())).thenAnswer((call) async {
      writes.add(call.positionalArguments.single as SessionChange);
      return const Committed();
    });
  });
  tearDown(() => writer.dispose());

  Future<CommitResult> admit() =>
      writer.append(id: 'first', operations: [input], entries: [message]);
  RewindPlan plan() {
    final revision = writer.selected.value.revision;
    return revision.rewind(
      target: revision.targets(openId: 'o', sessionId: session.id).single,
      openId: 'o',
      sessionId: session.id,
      revisionId: 'rewound',
      newId: () => 'repair',
    )!;
  }

  test('create requires an empty store and a confirmed root', () async {
    Future<ReadSessionResult> create() => store.create(
      session: session,
      rootId: 'root',
      primaryId: 'primary',
    );
    when(store.read).thenAnswer((_) async => writer.selected.value);
    expect(await create(), isA<SessionUnreadable>());
    const damaged = SessionUnreadable('damaged');
    when(store.read).thenAnswer((_) async => damaged);
    expect(await create(), same(damaged));
    verifyNever(() => store.commit(any()));
    when(store.read).thenAnswer((_) async => const SessionMissing());
    when(
      () => store.commit(any()),
    ).thenAnswer((_) async => const CommitUnknown('lost'));
    when(
      () => store.reconcile(any()),
    ).thenAnswer((_) async => const Committed());
    final restored = await create() as SessionRestored;
    expect(restored.revision.version, 0);
    expect(restored.revision.positions['primary']!.headId, isNull);
    for (final refusal in [
      const WriteConflict(),
      const RolledBack('disk'),
      const CommitUnknown('offline'),
    ]) {
      when(() => store.commit(any())).thenAnswer((_) async => refusal);
      when(() => store.reconcile(any())).thenAnswer((_) async => refusal);
      expect(await create(), isA<SessionUnreadable>());
    }
  });

  test('a conflicting store version cannot publish the local change', () async {
    when(
      () => store.commit(any()),
    ).thenAnswer((_) async => const WriteConflict());
    expect(await admit(), isA<WriteConflict>());
    expect(writer.selected.value.revision, same(root));
  });

  test(
    'a save never publishes early, even with a second submission queued',
    () async {
      final pending = Completer<CommitResult>();
      final began = Completer<void>();
      when(() => store.commit(any())).thenAnswer((_) {
        began.complete();
        return pending.future;
      });
      final first = admit();
      await began.future;
      final duplicate = admit();
      expect(writer.selected.value.revision, same(root));
      pending.complete(const Committed());
      expect(await first, isA<Committed>());
      expect(await duplicate, isA<WriteConflict>());
      expect(writer.selected.value.entries['i'], same(message));
      verify(() => store.commit(any())).called(1);
    },
  );

  test('an uncommitted admission consumes neither input nor draft', () async {
    await admit();
    final rewind = plan();
    expect(
      await writer.select(plan: rewind, draftId: 'draft'),
      isA<Committed>(),
    );
    expect(
      await writer.select(plan: rewind, draftId: 'new'),
      isA<WriteConflict>(),
    );
    expect(
      await writer.append(id: 'stale', operations: [], resolvingDraft: 'wrong'),
      isA<WriteConflict>(),
    );
    expect(await admit(), isA<WriteConflict>());
    final held = writer.selected.value;
    final retry = held.draft!.original.retry(
      id: 'again',
      responseId: 'r2',
      revision: held.revision,
    )!;
    when(
      () => store.commit(any()),
    ).thenAnswer((_) async => const RolledBack('disk'));
    expect(
      await writer.append(
        id: 'second',
        operations: [retry],
        resolvingDraft: 'draft',
      ),
      isA<RolledBack>(),
    );
    expect(writer.hasOutstandingWrites, isFalse);
    expect(writer.selected.value, same(held));
    when(() => store.commit(any())).thenAnswer((_) async => const Committed());
    await writer.append(
      id: 'second',
      operations: [retry],
      resolvingDraft: 'draft',
    );
    expect(writer.selected.value.draft, isNull);
    expect(
      writer.selected.value.revision.positions['primary']!.responseId,
      'r2',
    );
    expect(writer.selected.value.entries['i'], same(message));
  });

  test(
    'unknown rewind holds publication through failed reconciliation',
    () async {
      await admit();
      final cut = plan();
      when(
        () => store.commit(any()),
      ).thenAnswer((_) async => const CommitUnknown('lost'));
      expect(
        await writer.select(plan: cut, draftId: 'd'),
        isA<CommitUnknown>(),
      );
      expect(writer.paused, isTrue);
      final bob = PositionChanged(id: 'b', agentId: 'bob', previousId: null);
      expect(
        await writer.append(id: 'b1', operations: [bob]),
        isA<CommitUnknown>(),
      );
      when(
        () => store.reconcile(any()),
      ).thenAnswer((_) async => const CommitUnknown('offline'));
      await writer.reconcile();
      expect(writer.paused, isTrue);
      expect(writer.selected.value.draft, isNull);
      when(
        () => store.reconcile(any()),
      ).thenAnswer((_) async => const Committed());
      expect(await writer.reconcile(), isA<Committed>());
      expect(await writer.reconcile(), isA<WriteConflict>());
      expect(writer.paused, isFalse);
      expect(writer.selected.value.draft!.id, 'd');
      expect(writer.selected.value.revision.operations, isEmpty);
    },
  );

  test(
    'a failed settlement does not roll back another agent on retry',
    () async {
      await admit();
      final end = PositionChanged(
        id: 'end',
        agentId: 'primary',
        previousId: 'input',
        outcome: HistoryOutcome.completed,
      );
      when(
        () => store.commit(any()),
      ).thenAnswer((_) async => const RolledBack('disk'));
      expect(
        await writer.append(id: 'pending', operations: [end]),
        isA<RolledBack>(),
      );
      expect(writer.reserved('primary'), isTrue);
      expect(
        await writer.append(id: 'later', operations: [end]),
        isA<WriteConflict>(),
      );
      expect(
        await writer.select(plan: plan(), draftId: 'd'),
        isA<WriteConflict>(),
      );
      when(() => store.commit(any())).thenAnswer((call) async {
        writes.add(call.positionalArguments.single as SessionChange);
        return const Committed();
      });
      final bob = PositionChanged(id: 'b', agentId: 'bob', previousId: null);
      await writer.append(id: 'b1', operations: [bob]);
      expect(await writer.retry('pending'), isA<Committed>());
      expect(writes.last.revision.parentId, 'b1');
      expect(writes.last.revision.changes.single, same(end));
      expect(writer.selected.value.revision.positions['bob']!.id, 'b');
      expect(writer.hasOutstandingWrites, isFalse);
      expect(await writer.retry('pending'), isA<WriteConflict>());
    },
  );

  test(
    'refuses absent dependencies, diverging entries and stale predecessors',
    () async {
      await admit();
      for (final op in [
        HistoryEffect(id: 'effect', agentId: 'bob', originId: 'hidden'),
        PositionChanged(id: 'broken', agentId: 'primary', previousId: null),
        PositionChanged(
          id: 'invalid',
          agentId: 'primary',
          previousId: 'input',
          entries: const [HistoryEntry(id: 'x', parentId: null)],
        ),
      ]) {
        expect(
          await writer.append(id: 'r2', operations: [op]),
          isA<WriteConflict>(),
        );
      }
      expect(writes, hasLength(1));
    },
  );
}
