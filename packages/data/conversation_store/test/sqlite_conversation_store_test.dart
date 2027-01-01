import 'package:agentic_session/agentic_session.dart';
import 'package:conversation_protocol/conversation_protocol.dart';
import 'package:conversation_store/conversation_store.dart';
import 'package:mocktail/mocktail.dart';
import 'package:raindrop/raindrop.dart';
import 'package:sqlite3/common.dart';
import 'package:test/test.dart';

class _Connection extends Mock implements CommonDatabase {}

class _Statement extends Mock implements CommonPreparedStatement {}

class _Database extends Mock implements Raindrop {}

class _Transaction extends Mock
    implements RaindropExecutor<TransactionDelegate> {}

class _Delegate extends Mock implements TransactionDelegate {}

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
  final tx = _Transaction();
  final delegate = _Delegate();
  final db = _Database();
  final store = SqliteConversationStore(db, 's');
  final next = _root.append(id: 'next', operations: [_position]);
  final tip = ['s', 'p', 'root', 0];
  final header = [
    's',
    '/folder',
    'p',
    0,
    0,
    'next',
    null,
    null,
    1,
    'root',
    null,
  ];
  final selected = [_position.id, _position.toJson()];
  final payload = [_entry.id, _entry.toJson()];
  void replies(List<DatabaseResult> results) {
    final iterator = results.iterator;
    when(() => tx.execute(any(), any())).thenAnswer((_) async {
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
    reset(tx);
    reset(delegate);
    run<CommitResult>();
    run<ReadSessionResult>();
    when(() => tx.delegate).thenReturn(delegate);
    when(delegate.rollback).thenThrow(const TransactionRollback());
  });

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
      () => connection.prepare(any(that: contains('CREATE TABLE revisions'))),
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
    verifyNever(() => tx.execute(any(), any()));
    for (final current in [
      _result(),
      _result([
        ['other', 'p', 'root', 0],
      ]),
      _result([
        ['s', 'p', 'old', 0],
      ]),
    ]) {
      replies([current]);
      expect(await store.commit(_change(next)), isA<WriteConflict>());
    }
    verify(() => tx.execute(any(), any())).called(3);
  });

  test('resolves a lost acknowledgement by exact contents', () async {
    replies([_result(), _result(), _result()]);
    expect(await store.commit(_change(_root)), isA<Committed>());
    final args =
        verify(
              () => tx.execute(
                any(that: startsWith('INSERT INTO revisions')),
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
      for (final failure in [2, 5, 6, null]) {
        replies([
          _result([tip]),
          _result(),
          for (var i = 2; i <= 6; i++) _result([], i == failure ? 0 : 1),
        ]);
        final result = await store.commit(_change(next));
        expect(result, failure == null ? isA<Committed>() : isA<RolledBack>());
      }
      verify(delegate.rollback).called(3);
      verifyNever(() => db.execute(any(), any()));
    },
  );

  test('storage errors leave the outcome unknown', () async {
    when(() => tx.execute(any(), any())).thenThrow(StateError('offline'));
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
        [...header]
          ..[6] = 'draft'
          ..[7] = 'a',
      ]),
      _result([selected]),
      _result([
        ['a', original.toJson()],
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
          ['other'],
        ]),
      ],
      [
        _result([header]),
        _result([selected, selected]),
      ],
      [
        _result([header]),
        _result([
          selected,
          [foreign.id, foreign.toJson()],
        ]),
      ],
      [
        _result([header]),
        _result([
          [broken.id, broken.toJson()],
        ]),
      ],
      [
        _result([header]),
        _result([selected]),
        _result(),
      ],
      [
        _result([header]),
        _result([
          ['wrong', selected.last],
        ]),
      ],
      [
        _result([header]),
        _result([selected]),
        _result([
          ['wrong', payload.last],
        ]),
      ],
      [
        _result([
          [...header]
            ..[6] = 'd'
            ..[7] = 'first',
        ]),
        _result(),
        _result([selected]),
      ],
    ]) {
      replies(sequence);
      expect(await store.read(), isA<SessionUnreadable>());
    }
  });
}
