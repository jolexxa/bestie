import 'package:agentic_session/agentic_session.dart';
import 'package:conversation_protocol/conversation_protocol.dart';
import 'package:conversation_store/conversation_store.dart';
import 'package:file/memory.dart';
import 'package:mocktail/mocktail.dart';
import 'package:sqlite3/common.dart';
import 'package:test/test.dart';

class _Sqlite extends Mock implements CommonSqlite3 {}

class _Connection extends Mock implements CommonDatabase {}

class _Store extends Mock implements ConversationStore {}

class _Initializer extends Mock {
  Future<ConversationStore> initialize(CommonDatabase connection, String id);
}

final _session = SessionIdentity(
  id: 'saved',
  workingDirectory: '/work',
  createdAt: DateTime.utc(2027),
);

final _root = SessionRevision(
  id: 'root',
  primaryId: 'primary',
  version: 0,
  operations: [],
);

SessionRestored _restored({
  SessionRevision? revision,
  RewindDraft? draft,
  Map<String, ConversationEntry> entries = const {},
}) => SessionRestored(
  session: _session,
  revision: revision ?? _root,
  updatedAt: _session.createdAt,
  draft: draft,
  entries: entries,
);

ResultSet _row(String key, String value) => ResultSet(
  [key],
  null,
  [
    [value],
  ],
);

void main() {
  late MemoryFileSystem fs;
  late _Sqlite sqlite;
  late _Connection lock;
  late _Connection db;
  late _Store store;
  late _Initializer factory;
  late ConversationCatalog catalog;
  const path = '/sessions/saved/session.db';

  void prepare() => fs.file(path).createSync(recursive: true);

  Future<OpenConversationResult> create() =>
      catalog.create(_session, primaryId: 'primary', revisionId: 'root');

  setUpAll(() {
    registerFallbackValue(
      SessionChange(
        session: _session,
        revision: _root,
        updatedAt: _session.createdAt,
      ),
    );
  });

  setUp(() {
    fs = MemoryFileSystem.test();
    sqlite = _Sqlite();
    db = _Connection();
    lock = _Connection();
    store = _Store();
    factory = _Initializer();
    catalog = ConversationCatalog(
      directory: '/sessions',
      fileSystem: fs,
      sqlite: sqlite,
      initialize: factory.initialize,
    );
    when(() => sqlite.open('/sessions/.locks/saved.lock')).thenReturn(lock);
    when(() => sqlite.open(path)).thenReturn(db);
    when(() => sqlite.open(path, mode: OpenMode.readWrite)).thenReturn(db);
    when(() => db.select(any(that: contains('migrations')))).thenReturn(
      _row('tag', '0000_session'),
    );
    when(() => db.select('SELECT id FROM session')).thenReturn(
      _row('id', 'saved'),
    );
    when(() => factory.initialize(db, 'saved')).thenAnswer((_) async => store);
    when(store.read).thenAnswer((_) async => _restored());
  });

  test('creates the root only for an unclaimed directory', () async {
    when(store.read).thenAnswer((_) async => const SessionMissing());
    when(() => store.commit(any())).thenAnswer((_) async => const Committed());
    final opened = await create() as ConversationOpened;
    expect(opened.restored.revision.id, 'root');
    expect(opened.summary.hasUserMessage, isFalse);
    expect(opened.close(), isA<ConversationClosed>());
    expect(opened.close(), isA<ConversationClosed>());
    verifyInOrder([
      () => lock.execute('BEGIN EXCLUSIVE'),
      () => sqlite.open(path),
      () => factory.initialize(db, 'saved'),
      () => store.commit(any()),
      db.close,
      lock.close,
    ]);
    expect(await create(), isA<ConversationUnavailable>());
    verifyNever(() => store.commit(any()));
  });

  test('open after removal never recreates the database', () async {
    expect(await catalog.open('saved'), isA<ConversationAbsent>());
    expect(fs.directory('/sessions/saved').existsSync(), isFalse);
    fs.directory('/sessions/saved').createSync();
    expect(await catalog.open('saved'), isA<ConversationAbsent>());
    verifyNever(() => sqlite.open(path));
    verify(lock.close).called(2);
  });

  test('busy, unknown format and mismatched identity skip migration', () async {
    prepare();
    for (final code in [SqlError.SQLITE_BUSY, SqlError.SQLITE_IOERR]) {
      when(() => lock.execute(any())).thenThrow(
        SqliteException(extendedResultCode: code, message: 'lock'),
      );
      expect(
        await catalog.open('saved'),
        code == SqlError.SQLITE_BUSY
            ? isA<ConversationBusy>()
            : isA<ConversationUnavailable>(),
      );
    }
    reset(lock);
    when(() => db.select('SELECT id FROM session')).thenReturn(
      _row('id', 'moved'),
    );
    expect(await catalog.open('saved'), isA<ConversationUnavailable>());
    for (final tags in [ResultSet([], null, []), _row('tag', 'future')]) {
      when(() => db.select(any(that: contains('migrations')))).thenReturn(tags);
      expect(await catalog.clear('saved'), isA<ConversationUnavailable>());
    }
    verifyNever(() => factory.initialize(db, 'saved'));
    expect(fs.file(path).existsSync(), isTrue);
  });

  test('migration and read refusals release both resources', () async {
    prepare();
    for (final failure in [
      const SessionMissing(),
      const SessionUnreadable('bad'),
    ]) {
      when(store.read).thenAnswer((_) async => failure);
      expect(await catalog.open('saved'), isA<ConversationUnavailable>());
    }
    when(
      () => factory.initialize(db, 'saved'),
    ).thenThrow(StateError('migrate'));
    expect(await catalog.open('saved'), isA<ConversationUnavailable>());
    verify(db.close).called(3);
    verify(lock.close).called(3);
  });

  test('failed close retains the lock for a retry', () async {
    prepare();
    final opened = await catalog.open('saved') as ConversationOpened;
    when(db.close).thenThrow(StateError('busy'));
    final failure = opened.close() as ConversationCloseFailed;
    verifyNever(lock.close);
    reset(db);
    expect(failure.retry(), isA<ConversationClosed>());
    verifyInOrder([db.close, lock.close]);
  });

  test('only removes a verified store under its external lock', () async {
    prepare();
    fs.directory('/sessions/saved/agents').createSync();
    fs.directory('/sessions/saved/images').createSync();
    fs.file('/sessions/saved/legacy.json').createSync();
    expect(await catalog.clear('saved'), isA<ConversationUnavailable>());
    expect(fs.file(path).existsSync(), isTrue);
    fs.file('/sessions/saved/legacy.json').deleteSync();
    when(db.close).thenThrow(StateError('busy'));
    expect(await catalog.clear('saved'), isA<ConversationUnavailable>());
    expect(fs.file(path).existsSync(), isTrue);
    when(db.close).thenReturn(null);
    when(lock.close).thenAnswer((_) {
      expect(fs.file(path).existsSync(), isFalse);
    });
    final result = await catalog.clearAll();
    expect(result.cleared, {'saved'});
    expect(result.issues, isEmpty);
    expect(fs.directory('/sessions/.locks').existsSync(), isTrue);
  });

  test('listing reports failed cleanup without forgetting its owner', () async {
    prepare();
    when(lock.close).thenThrow(StateError('close'));
    final listing = await catalog.list();
    expect(listing.summaries.single.id, 'saved');
    final issue = listing.issues['saved']! as ConversationUnavailable;
    reset(lock);
    expect(issue.cleanup!.retry(), isA<ConversationClosed>());
    verify(db.close).called(1);
  });

  test('clear all skips active, busy, linked and legacy folders', () async {
    expect((await catalog.list()).summaries, isEmpty);
    prepare();
    fs.file('/sessions/active/session.db').createSync(recursive: true);
    fs.file('/sessions/legacy/old.json').createSync(recursive: true);
    fs.link('/sessions/link').createSync('/sessions/active');
    when(() => lock.execute(any())).thenThrow(
      SqliteException(
        extendedResultCode: SqlError.SQLITE_BUSY,
        message: 'busy',
      ),
    );
    final cleared = await catalog.clearAll(activeId: 'active');
    expect(cleared.cleared, isEmpty);
    expect(cleared.issues.keys, unorderedEquals(['saved', 'active']));
    expect(cleared.issues.values, everyElement(isA<ConversationBusy>()));
    expect(fs.file('/sessions/legacy/old.json').existsSync(), isTrue);
    expect(fs.file('/sessions/active/session.db').existsSync(), isTrue);
    expect(fs.file(path).existsSync(), isTrue);
    expect((await catalog.list()).issues['saved'], isA<ConversationBusy>());
  });

  test('rejects links and invalid paths before database access', () async {
    expect(await catalog.open('../saved'), isA<ConversationUnavailable>());
    fs.directory('/other').createSync();
    fs.link('/sessions').createSync('/other');
    expect(await catalog.open('saved'), isA<ConversationUnavailable>());
    expect((await catalog.list()).failure, isA<ConversationUnavailable>());
    expect((await catalog.clearAll()).failure, isA<ConversationUnavailable>());
    fs.link('/sessions').deleteSync();
    fs
        .link('/sessions/.locks/saved.lock')
        .createSync('/other', recursive: true);
    expect(await catalog.open('saved'), isA<ConversationUnavailable>());
    fs.link('/sessions/.locks/saved.lock').deleteSync();
    fs.link(path).createSync('/other', recursive: true);
    expect(await catalog.open('saved'), isA<ConversationUnavailable>());
    verifyNever(() => sqlite.open(path, mode: OpenMode.readWrite));
  });

  test('root draft survives filtering and displaced text stays hidden', () {
    final old = PositionChanged(
      id: 'old',
      agentId: 'primary',
      previousId: null,
      admission: Admission(preRevisionId: 'root', userEntryId: 'old'),
      entries: const [HistoryEntry(id: 'old', parentId: null)],
    );
    final draft = RewindDraft(id: 'draft', original: old);
    final entries = <String, ConversationEntry>{
      'old': _message('old', 'Displaced'),
      'worker': _message('worker', 'Secret'),
      'prompt': _message('prompt', ' Visible '),
      'empty': _message('empty', '   '),
      'result': _message('result', 'Answered', role: Role.assistant),
      'notice': NoticeEntry(
        id: 'notice',
        timestamp: _session.createdAt,
        text: 'hidden',
      ),
      'summary': CompactionEntry(
        id: 'summary',
        timestamp: _session.createdAt,
        summary: 'Folded',
        tokensBefore: 2,
      ),
    };
    final empty = _restored(draft: draft, entries: entries).summary;
    expect(empty.hasUserMessage, isTrue);
    expect(empty.firstUserMessage, 'Draft');
    expect(empty.searchText, isEmpty);
    final selected = _root.append(
      id: 'next',
      operations: [
        PositionChanged(
          id: 'worker',
          agentId: 'peer',
          previousId: null,
          entries: const [HistoryEntry(id: 'worker', parentId: null)],
        ),
        PositionChanged(
          id: 'prompt',
          agentId: 'primary',
          previousId: null,
          entries: const [
            HistoryEntry(id: 'prompt', parentId: null),
            HistoryEntry(id: 'empty', parentId: 'prompt'),
            HistoryEntry(id: 'result', parentId: 'empty'),
            HistoryEntry(id: 'notice', parentId: 'result'),
            HistoryEntry(id: 'summary', parentId: 'notice'),
          ],
        ),
      ],
    );
    final summary = _restored(
      revision: selected,
      draft: draft,
      entries: entries,
    ).summary;
    expect(summary.firstUserMessage, 'Visible');
    expect(summary.searchText, 'visible\nanswered\nfolded');
  });
}

MessageEntry _message(String id, String text, {Role role = Role.user}) =>
    MessageEntry(
      id: id,
      timestamp: _session.createdAt,
      responseId: 1,
      entry: TranscriptEntry(
        id: TranscriptEntryId.v7(),
        role: role,
        blocks: [
          TranscriptParagraphBlock(id: TranscriptBlockId.v7(), text: text),
        ],
      ),
    );
