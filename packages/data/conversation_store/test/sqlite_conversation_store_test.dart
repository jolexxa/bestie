import 'package:agentic_session/agentic_session.dart';
import 'package:conversation_protocol/conversation_protocol.dart';
import 'package:conversation_store/conversation_store.dart';
import 'package:conversation_store/src/schema/tables.dart' as schema;
import 'package:mocktail/mocktail.dart';
import 'package:raindrop/raindrop.dart';
import 'package:raindrop_sqlite/raindrop_sqlite.dart' show SQLiteDialect;
import 'package:sqlite3/common.dart';
import 'package:test/test.dart';

class _Connection extends Mock implements CommonDatabase {}

class _Statement extends Mock implements CommonPreparedStatement {}

class _Database extends Mock implements Raindrop {}

class _Delegate extends Mock implements TransactionDelegate {}

/// Keep the SQL builders intact while mocking the transaction boundary.
final class _Driver extends TransactionDelegate {
  const _Driver(this.mock) : super(const SQLiteDialect());

  final TransactionDelegate mock;

  @override
  Future<DatabaseResult> execute(String query, List<Object?> values) =>
      mock.execute(query, values);

  @override
  Future<void> rollback() => mock.rollback();

  @override
  Future<T> transaction<T>(Future<T> Function(TransactionDelegate) action) =>
      mock.transaction(action);
}

final _session = SessionIdentity(
  id: 's',
  workingDirectory: '/folder',
  createdAt: DateTime.utc(2027),
);
final _root = SessionRevision(
  id: 'root',
  version: 0,
  primaryId: 'p',
  operations: [],
);
final _entry = NoticeEntry(
  id: 'one',
  timestamp: _session.createdAt,
  text: 'hello',
);
final _position = PositionChanged(
  id: 'first',
  agentId: 'p',
  previousId: null,
  entries: const [HistoryEntry(id: 'one', parentId: null)],
);

SessionChange _change(SessionRevision revision) => SessionChange(
  session: _session,
  revision: revision,
  updatedAt: _session.createdAt,
  entries: revision.version == 0 ? [] : [_entry],
);

DatabaseResult _result([
  List<List<Object?>> rows = const [],
  int affected = 1,
]) => DatabaseResult(
  columns: const [],
  rows: rows,
  rowsAffected: affected,
  lastInsertedRowId: null,
);

void main() {
  final delegate = _Delegate();
  final tx = RaindropExecutor<TransactionDelegate>(
    _Driver(delegate),
    logger: const NoopLogger(),
  );
  final db = _Database();
  final store = SqliteConversationStore(db, 's');
  final next = _root.append(id: 'next', operations: [_position]);
  List<Object?> sessionRow(
    String selected, {
    String id = 's',
    String? draft,
    String? original,
  }) => [1, id, '/folder', 'p', 0, 0, selected, draft, original];
  final tip = sessionRow('root');
  final header = sessionRow('next');
  final head = _result([
    ['next', 1, 'root', null, 'proof'],
  ]);
  final selected = [_position.id, _position.toJson()];
  final payload = [_entry.id, _entry.toJson()];
  void replies(List<DatabaseResult> results) {
    final iterator = results.iterator;
    when(() => delegate.execute(any(), any())).thenAnswer((_) async {
      if (!iterator.moveNext()) fail('Unexpected query');
      return iterator.current;
    });
  }

  void run<T extends Object>() {
    Future<T> placeholder(RaindropExecutor<TransactionDelegate> sql) =>
        throw UnimplementedError();
    registerFallbackValue(placeholder);
    when(() => db.transaction<T>(any())).thenAnswer((invocation) {
      final work =
          invocation.positionalArguments.single
              as Future<T> Function(RaindropExecutor<TransactionDelegate>);
      return work(tx);
    });
  }

  setUp(() {
    reset(delegate);
    run<CommitResult>();
    run<ReadSessionResult>();
    when(delegate.rollback).thenThrow(const TransactionRollback());
  });

  test(
    'decodes parent and receipt identities without conflating order',
    () async {
      replies([
        _result([
          ['branch', 7, 'step'],
        ]),
        _result([
          ['step', 2, 'e'],
        ]),
        _result([
          ['worker', 'e', 'parent', 'proof', '{}'],
        ]),
        _result(),
      ]);
      final change = (await tx.select().from(schema.changes)).single;
      final placement = (await tx.select().from(schema.placements)).single;
      final entry = (await tx.select().from(schema.entries)).single;
      expect(change.revision, 'branch');
      expect(change.ordinal, 7);
      expect(placement.operation, change.operation);
      expect(placement.ordinal, 2);
      expect(placement.entry, entry.id);
      expect(entry.agent, 'worker');
      expect(entry.parent, 'parent');
      expect(entry.evidence, 'proof');
      expect(entry.body, '{}');
      await tx.insert(into: schema.placements).values([placement]);
      verify(
        () => delegate.execute(
          any(that: startsWith('INSERT INTO "placements"')),
          ['step', 2, 'e'],
        ),
      ).called(1);
    },
  );

  test('enables foreign keys and migrates the borrowed connection', () async {
    final connection = _Connection();
    final statement = _Statement();
    when(
      () => connection.select('SELECT sqlite_version() AS version'),
    ).thenReturn(
      ResultSet(
        ['version'],
        null,
        [
          ['3.44.0'],
        ],
      ),
    );
    when(() => connection.prepare(any())).thenReturn(statement);
    when(() => connection.updatedRows).thenReturn(0);
    when(() => connection.lastInsertRowId).thenReturn(0);
    when(() => statement.isReadOnly).thenReturn(false);
    when(() => statement.select(any())).thenReturn(ResultSet([], null, []));
    final opened = await SqliteConversationStore.initialize(connection, 's');
    expect(opened.id, 's');
    verify(() => connection.execute('PRAGMA foreign_keys = ON')).called(1);
    verify(
      () => connection.prepare(any(that: contains('CREATE TABLE "revisions"'))),
    ).called(1);
    verifyNever(connection.close);
  });

  test('checks identity and the current revision before writes', () async {
    final wrong = SqliteConversationStore(db, 'elsewhere');
    expect(await wrong.commit(_change(next)), isA<WriteConflict>());
    expect(await wrong.reconcile(_change(next)), isA<WriteConflict>());
    final invalid = _root.append(
      id: 'stale',
      operations: [
        PositionChanged(
          id: 'operation',
          agentId: 'p',
          previousId: null,
          admission: Admission(preRevisionId: 'other', userEntryId: 'one'),
        ),
      ],
    );
    expect(await store.commit(_change(invalid)), isA<WriteConflict>());
    verifyNever(() => delegate.execute(any(), any()));
    for (final current in [
      _result(),
      _result([
        sessionRow('root', id: 'other'),
      ]),
      _result([
        sessionRow('old'),
      ]),
    ]) {
      replies([current]);
      final observed = await store.commit(_change(next));
      if (observed is CommitUnknown) fail(observed.reason);
      expect(observed, isA<WriteConflict>());
    }
    verify(() => delegate.execute(any(), any())).called(3);
  });

  test('resolves a lost acknowledgement by exact contents', () async {
    replies([_result(), _result(), _result()]);
    expect(await store.commit(_change(_root)), isA<Committed>());
    final args =
        verify(
              () => delegate.execute(
                any(that: startsWith('INSERT INTO "revisions"')),
                captureAny(),
              ),
            ).captured.single
            as List<Object?>;
    final proof = _result([
      [args.last],
    ]);
    replies([
      _result([tip]),
      proof,
      proof,
      _result(),
      _result([
        ['mismatch'],
      ]),
    ]);
    expect(await store.commit(_change(_root)), isA<Committed>());
    expect(await store.reconcile(_change(_root)), isA<Committed>());
    expect(await store.reconcile(_change(next)), isA<RolledBack>());
    expect(await store.reconcile(_change(next)), isA<WriteConflict>());
  });

  test(
    'uses the transaction executor and rolls back every late refusal',
    () async {
      for (final failure in ['duplicate', 'parent', 'selection', null]) {
        replies([
          _result([tip]),
          _result([
            [0],
          ]),
          _result(),
          _result([
            if (failure != 'duplicate') [_position.id, 'p', _position.toJson()],
          ]),
          _result(),
          if (failure == 'duplicate')
            _result([
              ['different'],
            ])
          else ...[
            _result(),
            _result([], failure == 'parent' ? 0 : 1),
            _result([if (failure != 'selection') header]),
          ],
        ]);
        final result = await store.commit(_change(next));
        expect(result, failure == null ? isA<Committed>() : isA<RolledBack>());
      }
      verify(delegate.rollback).called(3);
      verifyNever(() => db.execute(any(), any()));
    },
  );

  test('storage errors leave the outcome unknown', () async {
    when(() => delegate.execute(any(), any())).thenThrow(StateError('offline'));
    expect(await store.commit(_change(next)), isA<CommitUnknown>());
    expect(await store.reconcile(_change(next)), isA<CommitUnknown>());
    expect(await store.read(), isA<SessionUnreadable>());
  });

  test('loads the selected path and the displaced draft separately', () async {
    final original = PositionChanged(
      id: 'a',
      agentId: 'p',
      previousId: 'first',
      admission: Admission(preRevisionId: 'next', userEntryId: 'user'),
      entries: const [HistoryEntry(id: 'user', parentId: 'one')],
    );
    final user = NoticeEntry(
      id: 'user',
      timestamp: _session.createdAt,
      text: 'retry',
    );
    replies([
      _result([
        sessionRow('next', draft: 'draft', original: 'a'),
      ]),
      head,
      _result([selected]),
      _result([
        ['a', 'p', original.toJson()],
      ]),
      _result([
        payload,
        ['user', user.toJson()],
      ]),
    ]);
    final session = await store.read() as SessionRestored;
    expect(session.session.workingDirectory, '/folder');
    expect(session.revision.positions['p']!.headId, 'one');
    expect(session.draft!.original.id, 'a');
    expect(session.entries.keys, unorderedEquals(['one', 'user']));
  });

  test('distinguishes absence from corrupt paths and payloads', () async {
    replies([_result()]);
    expect(await store.read(), isA<SessionMissing>());
    final foreign = PositionChanged(
      id: 'moved',
      agentId: 'b',
      previousId: 'first',
    );
    final broken = PositionChanged(
      id: 'bad',
      agentId: 'p',
      previousId: null,
      entries: const [HistoryEntry(id: 'two', parentId: 'absent')],
    );
    for (final sequence in [
      [
        _result([
          sessionRow('next', id: 'other'),
        ]),
      ],
      [
        _result([header]),
        head,
        _result([selected, selected]),
      ],
      [
        _result([header]),
        head,
        _result([
          selected,
          [foreign.id, foreign.toJson()],
        ]),
      ],
      [
        _result([header]),
        head,
        _result([
          [broken.id, broken.toJson()],
        ]),
      ],
      [
        _result([header]),
        head,
        _result([selected]),
        _result(),
      ],
      [
        _result([header]),
        head,
        _result([
          ['wrong', selected.last],
        ]),
      ],
      [
        _result([header]),
        head,
        _result([selected]),
        _result([
          ['wrong', payload.last],
        ]),
      ],
      [
        _result([
          sessionRow('next', draft: 'd', original: 'first'),
        ]),
        head,
        _result(),
        _result([
          [_position.id, 'p', _position.toJson()],
        ]),
      ],
    ]) {
      replies(sequence);
      expect(await store.read(), isA<SessionUnreadable>());
    }
  });
}
