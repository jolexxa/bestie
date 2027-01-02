import 'package:agent_runtime_protocol/agent_runtime_protocol.dart'
    show ToolCallDefault;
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

  test('only open repairs unfinished turns and it does so once', () async {
    prepare();
    final state = _interrupted();
    when(store.read).thenAnswer((_) async => state);
    when(() => store.commit(any())).thenAnswer((_) async => const Committed());
    expect((await catalog.list()).summaries.single.id, 'saved');
    verifyNever(() => store.commit(any()));
    final opened = await catalog.open('saved') as ConversationOpened;
    final restored = opened.restored;
    final revision = restored.revision;
    expect(revision.parentId, state.revision.id);
    expect(revision.version, state.revision.version + 1);
    expect(revision.positions['primary']!.outcome, HistoryOutcome.interrupted);
    expect(revision.positions['worker']!.outcome, HistoryOutcome.interrupted);
    expect(revision.positions['worker']!.assignmentId, 'task');
    final change =
        verify(() => store.commit(captureAny())).captured.single
            as SessionChange;
    expect(change.revision, same(revision));
    expect(change.entries, hasLength(3));
    final join = revision.changes.whereType<PositionChanged>().first;
    expect(join.entries.map((row) => row.callId), ['A', 'B', 'C']);
    expect(join.entries.map((row) => row.evidenceId), ['known', null, 'job']);
    expect(join.entries.map((row) => row.parentId), [
      'assistant',
      join.entries.first.id,
      join.entries[1].id,
    ]);
    final responses = change.entries.values
        .cast<MessageEntry>()
        .map((row) => row.entry.toolResponseBlocks.single.response)
        .toList();
    expect((responses.first as ToolCallSucceeded).content, 'done');
    expect((responses[1] as ToolCallCanceled).message, contains('unknown'));
    expect(responses.last, isA<ToolCallInBackground>());
    final pending = revision.waiting('primary').single as ReportDelivery;
    expect(pending.producerId, 'job');
    expect(pending.report.callId, 'C');
    expect(pending.report.unknown, isTrue);
    expect(revision.waiting('worker'), isEmpty);
    expect(opened.close(), isA<ConversationClosed>());

    when(store.read).thenAnswer((_) async => restored);
    final reopened = await catalog.open('saved') as ConversationOpened;
    expect(reopened.restored.revision.id, revision.id);
    verifyNever(() => store.commit(any()));
    final session = AgenticSession(store: reopened.store, initial: restored);
    final next = await session.beginTurn(
      agentId: 'primary',
      messages: [_message('new', 'continue')],
    );
    expect(next, isA<TurnAdmitted>());
    expect(session.selected.value.revision.waiting('primary'), isEmpty);
    final jobs = session.journal('primary').entries.whereType<JobReportEntry>();
    expect(jobs.single.reports.single.unknown, isTrue);
    expect(await session.close(), isTrue);
    expect(reopened.close(), isA<ConversationClosed>());
  });

  test('unsettled handoffs survive closed assignments and drafts', () async {
    prepare();
    final state = _interrupted();
    final draft = RewindDraft(
      id: 'draft',
      original: PositionChanged(
        id: 'original',
        agentId: 'primary',
        previousId: null,
      ),
    );
    final completed = state.revision.append(
      id: 'closed',
      operations: [
        PositionChanged(
          id: 'joined',
          previousId: 'step',
          agentId: 'primary',
          entries: const [
            HistoryEntry(
              id: 'first',
              parentId: 'assistant',
              callId: 'A',
              evidenceId: 'known',
            ),
            HistoryEntry(id: 'second', parentId: 'first', callId: 'B'),
            HistoryEntry(
              id: 'third',
              parentId: 'second',
              callId: 'C',
              evidenceId: 'job',
            ),
          ],
          outcome: HistoryOutcome.completed,
        ),
        PositionChanged(
          id: 'finished',
          previousId: 'worker',
          agentId: 'worker',
          outcome: HistoryOutcome.stopped,
        ),
      ],
    );
    when(store.read).thenAnswer(
      (_) async => _restored(
        revision: completed,
        draft: draft,
        entries: state.entries,
      ),
    );
    when(
      () => store.commit(any()),
    ).thenAnswer((_) async => const CommitUnknown('io'));
    when(
      () => store.reconcile(any()),
    ).thenAnswer((_) async => const Committed());
    final opened = await catalog.open('saved') as ConversationOpened;
    final restored = opened.restored;
    expect(restored.revision.changes.single, isA<ReportDelivery>());
    expect(
      restored.revision.positions['primary']!.outcome,
      HistoryOutcome.completed,
    );
    expect(
      restored.revision.positions['worker']!.outcome,
      HistoryOutcome.stopped,
    );
    expect(restored.draft, same(draft));
    final change =
        verify(() => store.commit(captureAny())).captured.single
            as SessionChange;
    expect(change.draft, same(draft));
    verify(() => store.reconcile(change)).called(1);
    expect(opened.close(), isA<ConversationClosed>());
  });

  ReportDelivery report(
    String id, {
    bool unknown = false,
    String producer = 'job',
  }) => ReportDelivery(
    id: id,
    agentId: 'primary',
    producerId: producer,
    recipientId: 'primary',
    report: DeliveredJobReport(
      identity: const ToolCallIdentity(
        conversationId: 'saved',
        agentId: 'primary',
        responseId: 'attempt',
        callId: 'C',
      ),
      toolName: 'shell',
      unknown: unknown,
      succeeded: !unknown,
      body: unknown ? 'interrupted' : 'completed',
    ),
  );

  for (final unknown in [false, true]) {
    test(
      'reopening preserves the recorded job status, unknown=$unknown',
      () async {
        prepare();
        final saved = report('saved-report', unknown: unknown);
        when(store.read).thenAnswer((_) async => _interrupted(extra: [saved]));
        when(
          () => store.commit(any()),
        ).thenAnswer((_) async => const Committed());
        final opened = await catalog.open('saved') as ConversationOpened;
        expect(opened.restored.revision.waiting('primary').single, same(saved));
        expect(opened.close(), isA<ConversationClosed>());
      },
    );
  }

  test('recovery rejects a displaced or contradicted job receipt', () async {
    prepare();
    for (final receipts in [
      [report('foreign', producer: 'known')],
      [report('resolved'), report('lost', unknown: true)],
      [report('lost', unknown: true), report('resolved')],
      [report('lost', unknown: true), report('again', unknown: true)],
    ]) {
      when(store.read).thenAnswer((_) async => _interrupted(extra: receipts));
      expect(await catalog.open('saved'), isA<ConversationUnavailable>());
    }
    verifyNever(() => store.commit(any()));
  });

  group('assignment recovery', () {
    MessageDelivery opening(String id) => MessageDelivery(
      id: 'opening-$id',
      agentId: 'primary',
      producerId: 'ask',
      recipientId: 'worker',
      targetAssignmentId: id,
      opens: WorkerAssignment(id: id, name: 'ALICE'),
      message: const AgentMessage(
        from: 'primary',
        name: primaryAgentName,
        body: TextBody('Investigate'),
      ),
    );

    PositionChanged start(
      String id, {
      HistoryOutcome? outcome,
      String? previous,
    }) => PositionChanged(
      id: 'position-$id',
      agentId: 'worker',
      assignmentId: id,
      previousId: previous,
      responseId: 'response-$id',
      outcome: outcome,
      admission: Admission(preRevisionId: 'root', consumed: {'opening-$id'}),
    );

    Future<SessionRevision> recover(
      List<HistoryOperation> steps, {
      Map<String, ConversationEntry> entries = const {},
    }) async {
      prepare();
      final state = _restored(
        revision: _root.append(
          id: 'active',
          operations: [
            PositionChanged(
              id: 'ask',
              agentId: 'primary',
              previousId: null,
              outcome: HistoryOutcome.completed,
            ),
            ...steps,
          ],
        ),
        entries: entries,
      );
      when(store.read).thenAnswer((_) async => state);
      when(
        () => store.commit(any()),
      ).thenAnswer((_) async => const Committed());
      final opened = await catalog.open('saved') as ConversationOpened;
      expect(opened.close(), isA<ConversationClosed>());
      final restored = opened.restored;
      when(store.read).thenAnswer((_) async => restored);
      final reopened = await catalog.open('saved') as ConversationOpened;
      expect(reopened.restored, same(restored));
      expect(reopened.close(), isA<ConversationClosed>());
      return restored.revision;
    }

    RunOutcome result(SessionRevision selected, String id) {
      final notice = selected.waiting('primary').single as MessageDelivery;
      expect(notice.agentId, 'worker');
      expect(notice.message.from, 'worker');
      expect(notice.message.name, 'ALICE');
      expect(notice.message.assignmentId, id);
      expect(notice.dependencies, contains('opening-$id'));
      expect(notice.producerId, selected.positions['worker']!.id);
      verify(() => store.commit(any())).called(1);
      return (notice.message.body as SettledBody).outcome;
    }

    test(
      'a closed assignment sends its last answer once after a crash',
      () async {
        final revision = await recover(
          [
            opening('a'),
            start('a'),
            PositionChanged(
              id: 'answer',
              agentId: 'worker',
              assignmentId: 'a',
              previousId: 'position-a',
              responseId: 'response-a',
              entries: const [HistoryEntry(id: 'answer-row', parentId: null)],
              outcome: HistoryOutcome.completed,
            ),
          ],
          entries: {
            'answer-row': _message(
              'answer-row',
              'abcdefgh',
              role: Role.assistant,
            ),
          },
        );
        expect(result(revision, 'a'), const RunFinished(tokens: 2));
        expect(revision.changes, hasLength(1));
      },
    );

    test(
      'a never-admitted opening is closed as failed without a launch',
      () async {
        final revision = await recover([opening('a')]);
        expect(result(revision, 'a'), isA<RunFailed>());
        final closure = revision.changes.whereType<PositionChanged>().single;
        expect(closure.assignmentId, 'a');
        expect(closure.outcome, HistoryOutcome.failed);
        expect(closure.entries, isEmpty);
        expect(closure.dependencies, {'opening-a'});
      },
    );

    test('a pending stop closes the assignment with its exact cause', () async {
      final revision = await recover([
        opening('a'),
        start('a'),
        AssignmentStop(
          id: 'stop',
          agentId: 'worker',
          assignmentId: 'a',
          dependencies: {'opening-a'},
        ),
      ]);
      expect(result(revision, 'a'), const RunStopped());
      final terminal = revision.changes.whereType<PositionChanged>().single;
      expect(terminal.outcome, HistoryOutcome.stopped);
      expect(terminal.dependencies, {'stop'});
    });

    test(
      'an interrupted attempt reports failure without claiming success',
      () async {
        final revision = await recover([opening('a'), start('a')]);
        expect(result(revision, 'a'), isA<RunFailed>());
        expect(
          revision.positions['worker']!.outcome,
          HistoryOutcome.interrupted,
        );
      },
    );

    test('a selected interruption remains silent', () async {
      final revision = await recover([
        opening('a'),
        start('a', outcome: HistoryOutcome.interrupted),
      ]);
      expect(revision.waiting('primary'), isEmpty);
      verifyNever(() => store.commit(any()));
    });

    test('a prior consumed settlement cannot hide a failed wake', () async {
      final revision = await recover([
        opening('a'),
        start('a', outcome: HistoryOutcome.stopped),
        MessageDelivery(
          id: 'settled',
          agentId: 'worker',
          recipientId: 'primary',
          producerId: 'position-a',
          message: const AgentMessage(
            from: 'worker',
            name: AgentName('ALICE'),
            assignmentId: 'a',
            body: SettledBody(RunStopped()),
          ),
        ),
        PositionChanged(
          id: 'consumption',
          agentId: 'primary',
          previousId: 'ask',
          outcome: HistoryOutcome.completed,
          admission: Admission(
            preRevisionId: 'previous',
            consumed: {'settled'},
          ),
        ),
        opening('b'),
        start('b', previous: 'position-a', outcome: HistoryOutcome.failed),
      ]);
      expect(result(revision, 'b'), isA<RunFailed>());
      expect(revision.changes, hasLength(1));
    });
  });

  test('malformed steps and partial joins cannot fabricate outcomes', () async {
    prepare();
    for (final bad in [
      _interrupted(
        extra: [
          ReportDelivery(
            id: 'misdirected',
            agentId: 'primary',
            recipientId: 'worker',
            producerId: 'job',
            report: const DeliveredJobReport(
              identity: ToolCallIdentity(
                conversationId: 'saved',
                agentId: 'primary',
                responseId: 'attempt',
                callId: 'C',
              ),
              toolName: 'shell',
              succeeded: true,
              body: 'finished',
            ),
          ),
        ],
      ),
      _interrupted(calls: ['A', 'C']),
      _interrupted(calls: ['missing']),
      _interrupted(responseId: null),
      _interrupted(
        extra: [
          CallEvidence(
            id: 'duplicate',
            stepId: 'step',
            agentId: 'primary',
            response: const ToolCallSucceeded(
              callId: 'C',
              toolName: 'shell',
              content: 'duplicate',
            ),
          ),
        ],
      ),
      _interrupted(
        extra: [
          PositionChanged(
            id: 'partial',
            agentId: 'primary',
            previousId: 'step',
            entries: const [
              HistoryEntry(id: 'first', parentId: 'assistant', callId: 'A'),
            ],
          ),
        ],
      ),
    ]) {
      when(store.read).thenAnswer((_) async => bad);
      expect(await catalog.open('saved'), isA<ConversationUnavailable>());
    }
    verifyNever(() => store.commit(any()));
    verify(lock.close).called(6);
  });

  test('failed recovery releases ownership without publishing a tip', () async {
    prepare();
    when(store.read).thenAnswer((_) async => _interrupted());
    when(
      () => store.reconcile(any()),
    ).thenAnswer((_) async => const CommitUnknown('io'));
    for (final result in [
      const WriteConflict(),
      const RolledBack('rollback'),
      const CommitUnknown('uncertain'),
    ]) {
      when(() => store.commit(any())).thenAnswer((_) async => result);
      expect(await catalog.open('saved'), isA<ConversationUnavailable>());
    }
    verify(() => store.reconcile(any())).called(1);
    verify(db.close).called(3);
    verify(lock.close).called(3);
    expect(await catalog.clear('saved'), isA<ConversationCleared>());
    verify(() => store.commit(any())).called(3);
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
    final active = fs.file('/sessions/active/session.db')
      ..createSync(recursive: true);
    final result = await catalog.clearAll(activeId: 'active');
    expect(active.existsSync(), isTrue);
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
    expect(cleared.issues.keys, ['saved']);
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

SessionRestored _interrupted({
  String? responseId = 'attempt',
  List<String> calls = const ['A', 'B', 'C'],
  List<HistoryOperation> extra = const [],
}) => _restored(
  revision: _root.append(
    id: 'active',
    operations: [
      PositionChanged(
        id: 'step',
        agentId: 'primary',
        previousId: null,
        responseId: responseId,
        entries: const [HistoryEntry(id: 'assistant', parentId: null)],
        calls: calls,
      ),
      CallEvidence(
        id: 'job',
        stepId: 'step',
        agentId: 'primary',
        response: const ToolCallInBackground(
          callId: 'C',
          toolName: 'shell',
          content: 'started',
        ),
      ),
      CallEvidence(
        id: 'known',
        stepId: 'step',
        agentId: 'primary',
        response: const ToolCallSucceeded(
          callId: 'A',
          toolName: 'shell',
          content: 'done',
        ),
      ),
      HistoryEffect(id: 'receipt', agentId: 'primary', originId: 'job'),
      PositionChanged(
        id: 'worker',
        agentId: 'worker',
        previousId: null,
        assignmentId: 'task',
        outcome: HistoryOutcome.stopping,
      ),
      ...extra,
    ],
  ),
  entries: {
    'assistant': MessageEntry(
      id: 'assistant',
      timestamp: _session.createdAt,
      responseId: 0,
      entry: TranscriptEntry(
        id: TranscriptEntryId.v7(),
        role: Role.assistant,
        blocks: [
          for (final id in ['A', 'B', 'C'])
            TranscriptToolCallBlock(
              id: TranscriptBlockId.v7(),
              toolCall: ToolCallDefault(
                id: id,
                name: 'shell',
                arguments: const {},
              ),
              stat: BlockStat(
                startedAt: _session.createdAt,
                endedAt: _session.createdAt,
              ),
            ),
        ],
      ),
    ),
  },
);
