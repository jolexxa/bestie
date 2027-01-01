import 'dart:async';

import 'package:agent_runtime_protocol/agent_runtime_protocol.dart'
    show ToolCallDefault, TranscriptSummaryBlock, TranscriptToolOutputBlock;
import 'package:agentic_session/agentic_session.dart';
import 'package:conversation_protocol/conversation_protocol.dart';
import 'package:mocktail/mocktail.dart';
import 'package:test/test.dart';
import 'package:tool_protocol/tool_protocol.dart'
    show JobRunningInBackground, ToolOutputKind;

class _Store extends Mock implements ConversationStore {}

final _now = DateTime.utc(2027);
final _root = SessionRestored(
  session: SessionIdentity(
    id: 'session',
    workingDirectory: '/work',
    createdAt: _now,
  ),
  revision: SessionRevision(
    id: 'root',
    version: 0,
    primaryId: 'p',
    operations: [],
  ),
  updatedAt: _now,
  draft: null,
  entries: {},
);

void main() {
  late AgenticSession session;
  late _Store store;
  late List<SessionChange> writes;

  setUpAll(() {
    registerFallbackValue(
      SessionChange(
        session: _root.session,
        revision: _root.revision,
        updatedAt: _now,
      ),
    );
  });

  setUp(() {
    store = _Store();
    writes = [];
    when(() => store.commit(any())).thenAnswer((invocation) async {
      writes.add(invocation.positionalArguments.single as SessionChange);
      return const Committed();
    });
    session = AgenticSession(store: store, initial: _root);
  });

  tearDown(() async {
    await session.close();
  });

  AgentJournal history([String id = 'p']) => session.history(id)!;

  Future<Turn> begin(
    String text, {
    String agent = 'p',
    String? assignment,
    String? draft,
    MessageOrigin origin = MessageOrigin.written,
    Set<String> dependencies = const {},
  }) async {
    final result = await session.beginTurn(
      agentId: agent,
      assignmentId: assignment,
      draftId: draft,
      messages: [_message(text, origin: origin)],
      dependencies: dependencies,
    );
    return (result as TurnAdmitted).turn;
  }

  Future<Rewound> rewind() async =>
      await session.rewindTo(session.targets.last) as Rewound;

  test('a rolled back settlement holds only its own assignment', () async {
    const message = AgentMessage(
      from: 'p',
      name: primaryAgentName,
      body: TextBody('go'),
    );
    await session.deliver(
      'alice',
      message: message,
      opens: const WorkerAssignment(id: 'task', name: 'ALICE'),
    );
    final worker = await begin('act', agent: 'alice', assignment: 'task');
    when(
      () => store.commit(any()),
    ).thenAnswer((_) async => const RolledBack('full'));
    final done = worker.finish(HistoryOutcome.completed).settledWrite();
    await session.needsSave.firstWhere((pending) => pending);
    final pending = session.pendingSaves.value;
    expect(pending.ids, session.failedWriteIds);
    expect(pending.affects('alice'), isTrue);
    expect(pending.affects('p'), isFalse);
    when(
      () => store.commit(any()),
    ).thenAnswer((_) async => const Committed());
    expect(
      await session.stopAssignment('alice', 'task'),
      isA<WriteConflict>(),
    );
    expect(
      await session.deliver(
        'alice',
        message: message,
        targetAssignmentId: 'task',
      ),
      isA<WriteConflict>(),
    );
    final parent = await begin('independent');
    expect(await parent.finish(HistoryOutcome.completed), isA<Committed>());
    expect(await session.retryPending(), isTrue);
    expect(await done, isA<Committed>());
    expect(session.pendingSaves.value.affects('alice'), isFalse);
  });

  test('the exact stop call governs a worker with a pending join', () async {
    await session.deliver(
      'alice',
      message: const AgentMessage(
        from: 'p',
        name: primaryAgentName,
        body: TextBody('go'),
      ),
      opens: const WorkerAssignment(id: 'task', name: 'ALICE'),
    );
    final worker = await begin('act', agent: 'alice', assignment: 'task');
    expect(worker.consumedSenders, ['p']);
    await worker.seal([
      _calls(['shell']),
    ]);
    final parent = await begin('stop alice');
    final stop = _calls(['end']);
    await parent.seal([stop]);
    expect(parent.dispatch(stop.entry.toolCallBlocks.single.toolCall), isTrue);
    final caller = session.outputs.lookup('p', 'end')!.identity;
    expect(
      await session.stopAssignment('alice', 'other'),
      isA<WriteConflict>(),
    );
    when(
      () => store.commit(any()),
    ).thenAnswer((_) async => const RolledBack('full'));
    final stopping = session
        .stopAssignment('alice', 'task', caller: caller)
        .settledWrite();
    await session.needsSave.firstWhere((pending) => pending);
    final blocked = session.pendingSaves.value;
    expect(blocked.affects('p'), isTrue);
    expect(blocked.affects('alice'), isTrue);
    expect(await session.stopAssignment('alice', 'task'), isA<WriteConflict>());
    when(() => store.commit(any())).thenAnswer((invocation) async {
      writes.add(invocation.positionalArguments.single as SessionChange);
      return const Committed();
    });
    expect(await session.retryPending(), isTrue);
    expect(await stopping, isA<Committed>());
    expect(await session.stopAssignment('alice', 'task'), isA<WriteConflict>());
    final accepted = writes.last.revision.changes.single as AssignmentStop;
    final decoded =
        HistoryOperationMapper.fromMap(accepted.toMap()) as AssignmentStop;
    expect(decoded.caller, caller);
    expect(decoded.dependencies, contains(parent.stepId));
    await parent.acknowledge(_answer('end'));
    await parent.join();
    await parent.finish(HistoryOutcome.completed);
    await worker.acknowledge(_answer('shell'));
    await worker.join();
    await worker.finish(HistoryOutcome.completed);
    expect(history('alice').position!.outcome, HistoryOutcome.stopped);
    final head = history('alice').position!.headId;
    await rewind();
    expect(history('alice').position!.outcome, HistoryOutcome.interrupted);
    expect(history('alice').position!.headId, head);
    expect(history('alice').entries.last.id, head);
  });

  test('output rights follow live dispatch and selected evidence', () async {
    final access = session.outputs;
    final turn = await begin('run a command');
    final row = _calls(['run', 'inspect']);
    final calls = row.entry.toolCallBlocks.map((block) => block.toolCall);
    expect(turn.dispatch(calls.first), isFalse);
    await turn.seal([row]);
    expect(access.lookup('p', 'run'), isNull);
    expect(turn.dispatch(calls.first), isTrue);
    expect(turn.dispatch(calls.first), isFalse);
    expect(turn.dispatch(calls.last), isTrue);
    final live = await access.watch('p', 'run').first;
    expect(live!.identity.responseId, turn.responseId);
    expect(live.readableBytes, isNull);
    expect(access.lookup('other', 'run'), isNull);
    final reader = access.lookup('p', 'inspect')!.identity;
    expect(access.lookup('p', 'missing', reader: reader), isNull);
    await turn.acknowledge(
      _answer('run'),
      artifact: 'output',
      readableBytes: 200,
    );
    final result = access.lookup('p', 'run', reader: reader);
    expect(result!.readableBytes, 200);
    expect(result.identity, live.identity);
    expect(result.evidenceId, isNot(live.evidenceId));
    expect(access.lookup('p', 'run', reader: live.identity), isNull);
    await turn.acknowledge(_answer('inspect'));
    final read = session.selected.value.revision.operations
        .whereType<CallEvidence>()
        .last;
    expect(read.dependencies, contains(result.evidenceId));
    expect(access.newest.single, result);
    await turn.join();
    await turn.finish(HistoryOutcome.completed);
    await rewind();
    expect(access.newest, isEmpty);
    expect(await access.watch('p', 'run').first, isNull);
  });

  test(
    'a scoped reader can only read an exact producer of the requested kind',
    () async {
      final turn = await begin('run it');
      final row = _calls(['call-1', 'reader'], toolName: 'bash');
      await turn.seal([row]);
      for (final block in row.entry.toolCallBlocks) {
        expect(turn.dispatch(block.toolCall), isTrue);
      }
      final access = session.outputs;
      final reader = access.lookup('p', 'reader')!.identity;
      final result = access.lookup(
        'p',
        'call-1',
        reader: reader,
        kind: ToolOutputKind.shell,
      );
      expect(result!.identity.callId, 'call-1');
      expect(result.identity.responseId, turn.responseId);
      expect(
        access.lookup('p', 'call-1', reader: reader, kind: ToolOutputKind.text),
        isNull,
      );
      expect(access.lookup('p', 'call', reader: reader), isNull);
      expect(
        access.lookup(
          'p',
          'call-1',
          reader: reader.copyWith(conversationId: 'other'),
        ),
        isNull,
      );
      expect(
        access.lookup(
          'p',
          'call-1',
          reader: reader.copyWith(responseId: 'earlier'),
        ),
        isNull,
      );
      expect(
        access.lookup('p', 'call-1', reader: reader.copyWith(agentId: 'other')),
        isNull,
      );
      await turn.interruptCalls();
      expect(access.lookup('p', 'call-1'), isNull);
    },
  );

  test(
    'a read of displaced work revokes an outstanding worker invocation',
    () async {
      final worker = await begin(
        'independent',
        agent: 'alice',
        assignment: 'A',
      );
      final row = _calls(['read']);
      await worker.seal([row]);
      expect(worker.dispatch(row.entry.toolCallBlocks.single.toolCall), isTrue);
      final reader = session.outputs.lookup('alice', 'read')!.identity;
      final registration = session.claim(reader)!;
      addTearDown(registration.release);
      final primary = await begin('later');
      await primary.finish(HistoryOutcome.completed);
      session.observe(reader, [primary.stepId]);
      final target = session.targets.single;
      final warning = await session.rewindTo(target) as RewindConfirmation;
      expect(warning.jobs, 1);
      final grant = session.settledJob(reader, 'shell');
      expect(
        await session.rewindTo(target, confirmed: warning),
        isA<Rewound>(),
      );
      expect(await grant, isFalse);
      expect(registration.current, isFalse);
      expect(session.outputs.lookup('alice', 'read'), isNull);
      expect(session.displacedCalls(warning.work), {reader});
    },
  );

  test('a handed-off command survives loss of a foreground sibling', () async {
    final worker = await begin('work', agent: 'alice', assignment: 'A');
    final row = _calls(['command', 'peer']);
    await worker.seal([row]);
    for (final block in row.entry.toolCallBlocks) {
      expect(worker.dispatch(block.toolCall), isTrue);
    }
    final command = session.outputs.lookup('alice', 'command')!.identity;
    final peer = session.outputs.lookup('alice', 'peer')!.identity;
    final registration = session.claim(command)!;
    addTearDown(registration.release);
    final other = session.claim(peer)!;
    addTearDown(other.release);
    final job = JobRunningInBackground(identity: command, toolName: 'shell');
    expect(session.background(job), isTrue);
    await worker.acknowledge(
      const ToolCallInBackground(
        callId: 'command',
        toolName: 'shell',
        content: 'working',
      ),
      readableBytes: 12,
    );
    expect(session.outputs.lookup('alice', 'command')!.readableBytes, isNull);
    final primary = await begin('later');
    await primary.finish(HistoryOutcome.completed);
    session.observe(peer, [primary.stepId]);
    final target = session.targets.single;
    final warning = await session.rewindTo(target) as RewindConfirmation;
    expect(warning.jobs, 1);
    expect(await session.rewindTo(target, confirmed: warning), isA<Rewound>());
    expect(registration.current, isTrue);
    expect(other.current, isFalse);
    expect(session.runningJobs('alice'), [job]);
    expect(session.jobEnded(command), isTrue);
    expect(session.outputs.lookup('alice', 'command')!.readableBytes, 12);
  });

  test(
    'a job reporting before handoff waits for its durable evidence',
    () async {
      final turn = await begin('run it');
      final row = _calls(['run']);
      await turn.seal([row]);
      expect(turn.dispatch(row.entry.toolCallBlocks.single.toolCall), isTrue);
      final identity = session.outputs.lookup('p', 'run')!.identity;
      final registration = session.claim(identity)!;
      addTearDown(registration.release);
      final job = JobRunningInBackground(identity: identity, toolName: 'shell');
      expect(session.background(job), isTrue);
      expect(session.background(job), isFalse);
      expect(session.runningJobs('p'), [job]);
      expect(session.jobEnded(identity), isTrue);
      expect(session.runningJobs('p'), isEmpty);
      var settled = false;
      final gate = session
          .settledJob(identity, 'shell')
          .then((value) => settled = value);
      when(
        () => store.commit(any()),
      ).thenAnswer((_) async => const RolledBack('full'));
      await turn.acknowledge(
        const ToolCallInBackground(
          callId: 'run',
          toolName: 'shell',
          content: 'started',
        ),
        readableBytes: 10,
      );
      expect(settled, isFalse);
      when(
        () => store.commit(any()),
      ).thenAnswer((_) async => const Committed());
      expect(await session.retryPending(), isTrue);
      expect(await gate, isTrue);
      expect(await session.settledJob(identity, 'other'), isFalse);

      expect(await turn.join(), isA<Committed>());
      expect(await turn.finish(HistoryOutcome.completed), isA<Committed>());
      final next = await begin('second prompt');
      final report = DeliveredJobReport(
        identity: identity,
        toolName: 'shell',
        succeeded: true,
        body: 'finished',
        readableBytes: 42,
      );
      expect(
        await session.saveReport(report.copyWith(toolName: 'other')),
        isA<WriteConflict>(),
      );
      when(
        () => store.commit(any()),
      ).thenAnswer((_) async => const RolledBack('full'));
      final delayed = await session.saveReport(report);
      expect(delayed, isA<RolledBack>());
      expect(session.pendingSaves.value.affects('p'), isFalse);
      expect(session.reportOrigin(identity), isNull);
      expect(await session.saveReport(report), isA<WriteConflict>());
      when(
        () => store.commit(any()),
      ).thenAnswer((_) async => const Committed());
      final answer = _message('second answer', role: Role.assistant);
      expect(
        await next.finish(HistoryOutcome.completed, entries: [answer]),
        isA<Committed>(),
      );
      expect(await session.retryPending(), isTrue);
      expect(
        history().entries.where((entry) => entry.id == answer.id),
        hasLength(1),
      );
      final followUp = await begin('third prompt');
      expect(await followUp.finish(HistoryOutcome.completed), isA<Committed>());
      expect(await delayed.recovery, isA<Committed>());
      expect(await session.saveReport(report), isA<Committed>());
      final selected = session.selected.value.revision.operations;
      expect(
        session.reportOrigin(identity),
        selected.whereType<ReportDelivery>().single.id,
      );
      expect(
        session.resultOrigin(identity.callId),
        selected.whereType<CallEvidence>().single.id,
      );
      expect(
        await session.saveReport(report.copyWith(body: 'different')),
        isA<WriteConflict>(),
      );
      final delivery = session.selected.value.revision.operations
          .whereType<ReportDelivery>()
          .single;
      expect(delivery.report, report);
      expect(session.outputs.lookup('p', 'run')!.readableBytes, 42);
    },
  );

  test('invalid input is inert and cannot reach the store', () async {
    for (final messages in [
      <MessageEntry>[],
      [_message(' \n ')],
      [_message('invented', role: Role.assistant)],
    ]) {
      expect(
        await session.beginTurn(agentId: 'p', messages: messages),
        isA<TurnUnavailable>(),
      );
    }
    expect(
      await session.beginTurn(
        agentId: 'p',
        compact: true,
        messages: [_message('no')],
      ),
      isA<TurnUnavailable>(),
    );
    expect(session.history('unknown'), isNull);
    expect(
      await session.beginTurn(
        agentId: 'unknown',
        messages: [_message('hello')],
      ),
      isA<TurnUnavailable>(),
    );
    expect(history().isEmpty, isTrue);
    expect(history().agentId, 'p');
    expect(history().conversationId, session.id);
    expect(history().workingDirectory, '/work');
    expect(history().createdAt, _now);
    expect(history().updatedAt, _now);
    expect(history().timeline.items, isEmpty);
    expect(history().hasFoldableHistory, isFalse);
    verifyNever(() => store.commit(any()));
  });

  test(
    'failed attempts can reuse the input without reviving old commands',
    () async {
      final turn = await begin('  original\n');
      final target = session.targets.single;
      final row = history().entries.single;
      expect(await session.rewindTo(target), isA<RewindUnavailable>());
      expect(
        await session.beginTurn(agentId: 'p', messages: [_message('overlap')]),
        isA<TurnUnavailable>(),
      );
      await turn.finish(HistoryOutcome.failed);
      final first = history();
      expect(first.position!.responseId, turn.responseId);
      final draft = (await rewind()).draft;
      expect(await session.rewindTo(target), isA<RewindUnavailable>());
      expect(await session.discardDraft('other'), isA<WriteConflict>());
      expect(
        await session.beginTurn(agentId: 'p', compact: true, draftId: draft.id),
        isA<TurnUnavailable>(),
      );
      final retry = await begin('  original\n', draft: draft.id);
      expect(retry.retry, isTrue);
      expect(retry.responseId, isNot(turn.responseId));
      expect(history().entries.single.id, row.id);
      expect(writes.last.entries, isEmpty);
      expect(await turn.finish(HistoryOutcome.completed), isA<WriteConflict>());
      expect(await turn.seal([]), isA<WriteConflict>());
      expect(await turn.admit([]), isA<WriteConflict>());
      expect(await turn.join(), isA<WriteConflict>());
      expect(await turn.acknowledge(_answer('late')), isA<WriteConflict>());
      await retry.finish(HistoryOutcome.failed);
      expect(await session.rewindTo(target), isA<RewindUnavailable>());
      expect(first.position!.responseId, turn.responseId);
      expect(history().position!.outcome, HistoryOutcome.failed);
      final selected = session.selected.value;
      final second = session.targets.single;
      await session.close();
      session = AgenticSession(store: store, initial: selected);
      expect(await session.rewindTo(second), isA<RewindUnavailable>());
      expect(history().position!.responseId, retry.responseId);
      expect(history().transcript.revision, selected.revision.version);
      final next = await rewind();
      expect(await session.discardDraft(next.draft.id), isA<Committed>());
      expect(session.selected.value.draft, isNull);
      expect(history().isEmpty, isTrue);
    },
  );

  test(
    'worker progress is retained across retry, edit and nested rewind',
    () async {
      final primary = await begin('Investigate');
      final start = history().position!.id!;
      final alice = await begin(
        'Check',
        agent: 'alice',
        assignment: 'A',
        dependencies: {start},
      );
      final a1 = history('alice').position!.id!;
      await primary.seal([
        _calls(['job']),
      ]);
      await primary.acknowledge(
        const ToolCallInBackground(
          callId: 'job',
          toolName: 'shell',
          content: 'started',
        ),
      );
      await primary.join();
      await primary.finish(HistoryOutcome.completed);
      final prefix = history().entries.length;
      await session.deliver('p', message: _ready, producerId: a1);
      final patch = await begin('Patch it\n');
      final batch = history().entries.skip(prefix).map((e) => e.id).toList();
      expect(history().entries[prefix], isA<AgentMessageEntry>());
      await patch.finish(HistoryOutcome.completed);
      final cut = await rewind();
      final report = DeliveredJobReport(
        identity: ToolCallIdentity(
          conversationId: session.id,
          agentId: 'p',
          responseId: primary.responseId,
          callId: 'job',
        ),
        toolName: 'shell',
        succeeded: true,
        body: 'done',
      );
      final unknown = DeliveredJobReport(
        identity: report.identity,
        toolName: report.toolName,
        succeeded: false,
        unknown: true,
        body: 'No proof of release',
      );
      expect(await session.saveReport(unknown), isA<Committed>());
      final receipts = await Future.wait([
        session.saveReport(report),
        session.saveReport(report),
      ]);
      expect(receipts, everyElement(isA<Committed>()));
      await alice.finish(HistoryOutcome.completed);
      final retry = await begin('Patch it\n', draft: cut.draft.id);
      expect(retry.retry, isTrue);
      expect(retry.consumedSenders, ['alice']);
      expect(history().entries.skip(prefix).map((e) => e.id), batch);
      expect(await retry.admit([]), isA<Committed>());
      expect(
        (session.selected.value.revision.waiting('p').single as ReportDelivery)
            .report,
        report,
      );
      await retry.admit([_message('steer')]);
      expect(session.targets, hasLength(2));
      await retry.finish(HistoryOutcome.completed);
      final again = await rewind();
      final edit = await begin('Patch it', draft: again.draft.id);
      expect(edit.retry, isFalse);
      expect(history().entries.whereType<JobReportEntry>(), hasLength(1));
      expect(session.selected.value.revision.waiting('p'), isEmpty);
      await edit.finish(HistoryOutcome.completed);
      expect(history('alice').position!.outcome, HistoryOutcome.completed);
      final before = await session.rewindTo(session.targets.first);
      expect(before, isA<Rewound>());
      expect(session.history('alice'), isNull);
      expect(history().isEmpty, isTrue);
    },
  );

  test('a changed origin makes a fresh input with original spelling', () async {
    final first = await begin('hello');
    await first.finish(HistoryOutcome.completed);
    final cut = await rewind();
    final turn = await begin(
      'hello',
      draft: cut.draft.id,
      origin: MessageOrigin.spoken,
    );
    expect(turn.retry, isFalse);
    final row = history().entries.single as MessageEntry;
    expect(row.origin, MessageOrigin.spoken);
    expect(row.id, isNot(cut.draft.original.entries.single.id));
  });

  test(
    'a changed attached block invalidates an otherwise identical retry',
    () async {
      MessageEntry input(String text) => _message(
        '',
        blocks: [
          TranscriptParagraphBlock(id: TranscriptBlockId.v7(), text: 'compare'),
          TranscriptToolOutputBlock(id: TranscriptBlockId.v7(), text: text),
        ],
      );
      final original = input('original');
      final first =
          await session.beginTurn(agentId: 'p', messages: [original])
              as TurnAdmitted;
      await first.turn.finish(HistoryOutcome.completed);
      final cut = await rewind();
      final edited = input('updated');
      final second =
          await session.beginTurn(
                agentId: 'p',
                draftId: cut.draft.id,
                messages: [edited],
              )
              as TurnAdmitted;
      expect(second.turn.retry, isFalse);
      expect(history().entries.single.id, edited.id);
    },
  );

  test('only adopted model input enters the transcript', () async {
    final turn = await begin('go');
    final notices = <ConversationEntry>[
      ModelNotificationEntry(id: 'status', timestamp: _now, text: 'transient'),
      ModelChangeEntry(
        id: 'model',
        timestamp: _now,
        modelId: 'example',
        displayName: 'Example',
        contextSize: 4096,
      ),
      NoticeEntry(id: 'notice', timestamp: _now, text: 'test'),
      JobRunningInBackgroundEntry(
        id: 'job',
        timestamp: _now,
        job: const JobRunningInBackground(
          identity: ToolCallIdentity(
            conversationId: 'session',
            agentId: 'p',
            responseId: 'r',
            callId: 'call',
          ),
          toolName: 'shell',
        ),
      ),
    ];
    await turn.seal(notices);
    await turn.finish(HistoryOutcome.completed);
    expect(history().entries.skip(1), notices);
    expect(history().transcript.entries.single.role, Role.user);
    final result =
        await session.beginTurn(agentId: 'p', compact: true) as TurnAdmitted;
    final checkpoint = CompactionEntry(
      id: TranscriptEntryId.v7().value.uuid,
      timestamp: _now,
      summary: 'memory',
      tokensBefore: 200,
    );
    await result.turn.finish(HistoryOutcome.completed, entries: [checkpoint]);
    expect(session.targets, hasLength(1));
    expect(
      history().transcript.activeWindow.single.id.value.uuid,
      checkpoint.id,
    );
  });

  test(
    'an old join is replaced without repeating the surviving effect',
    () async {
      final alice = await begin('Check', agent: 'alice', assignment: 'A');
      final primary = await begin('Stop peer');
      final instruction = history().position!.id!;
      await alice.seal([
        _calls(['A', 'B']),
      ]);
      await alice.acknowledge(
        _answer('B'),
        artifact: 'recording',
        readableBytes: 80,
      );
      expect(await alice.join(), isA<WriteConflict>());
      await alice.acknowledge(_answer('A'), dependencies: {instruction});
      expect(await alice.join(), isA<Committed>());
      final original = history('alice');
      expect(_responses(original).map((r) => r.callId), ['A', 'B']);
      await alice.finish(HistoryOutcome.completed);
      await primary.finish(HistoryOutcome.completed);
      await rewind();
      final selected = history('alice');
      expect(selected.position!.outcome, HistoryOutcome.interrupted);
      final repaired = _responses(selected);
      expect(repaired.first, isA<ToolCallCanceled>());
      expect(repaired.last, _answer('B'));
      expect(selected.entries.last.id, isNot(original.entries.last.id));
      expect(_responses(original).first, _answer('A'));
      final evidence = session.selected.value.revision.operations
          .whereType<CallEvidence>()
          .single;
      expect(evidence.readableBytes, 80);
      expect(evidence.artifact, 'recording');
      expect(writes.last.entries, hasLength(2));
      expect(
        writes
            .expand((write) => write.revision.changes)
            .whereType<CallEvidence>()
            .where((op) => op.callId == 'B')
            .map((op) => op.id)
            .toSet()
            .single,
        evidence.id,
      );
    },
  );

  test(
    'the first breakpoint prompt follows its retained tool exchange',
    () async {
      final worker = await begin('work', agent: 'alice', assignment: 'A');
      final start = history('alice').position!.id!;
      await worker.finish(HistoryOutcome.completed);
      await session.deliver('p', message: _ready, producerId: start);
      final active = await session.beginTurn(agentId: 'p') as TurnAdmitted;
      final turn = active.turn;
      await turn.seal([
        _calls(['tool']),
      ]);
      await turn.acknowledge(_answer('tool'));
      await turn.join();
      final checkpoint = CompactionEntry(
        id: TranscriptEntryId.v7().value.uuid,
        timestamp: _now,
        summary: 'summary',
        tokensBefore: 100,
        retainedEntries: 2,
      );
      await turn.seal([checkpoint]);
      await turn.admit([_message('first')]);
      await turn.admit([_message('later')]);
      expect(session.targets, hasLength(1));
      await turn.finish(HistoryOutcome.completed);
      final cut = await rewind();
      final prefix = history();
      expect(prefix.position!.outcome, HistoryOutcome.interrupted);
      expect(prefix.transcript.entries.last.id.value.uuid, checkpoint.id);
      final summary =
          prefix.transcript.entries.last.blocks.single
              as TranscriptSummaryBlock;
      expect(summary.retainedEntries, 2);
      expect(_responses(prefix).single, _answer('tool'));
      final retry = await begin('first', draft: cut.draft.id);
      expect(retry.retry, isTrue);
      expect(history().entries.last.id, cut.draft.original.entries.single.id);
      final row = history().entries.last as MessageEntry;
      expect(
        row.responseId,
        isNot((prefix.entries.first as AgentMessageEntry).responseId),
      );
      expect(_responses(history()), hasLength(1));
    },
  );

  test('only a complete, paired group allows the next step', () async {
    final turn = await begin('ask');
    final response = _message(
      '',
      role: Role.assistant,
      blocks: [
        TranscriptToolCallResponseBlock(
          id: TranscriptBlockId.v7(),
          response: _answer('a'),
        ),
      ],
    );
    expect(await turn.seal([response]), isA<WriteConflict>());
    for (final row in [
      response,
      _calls(['a']),
      _message('user'),
    ]) {
      expect(
        await turn.finish(HistoryOutcome.completed, entries: [row]),
        isA<WriteConflict>(),
      );
    }
    expect(
      await turn.seal([
        _calls(['a', 'a']),
      ]),
      isA<WriteConflict>(),
    );
    expect(
      await turn.seal([
        _calls(['']),
      ]),
      isA<WriteConflict>(),
    );
    expect(
      await turn.seal([
        _calls(['a', 'b']),
      ]),
      isA<Committed>(),
    );
    expect(await turn.acknowledge(_answer('unknown')), isA<WriteConflict>());
    expect(
      await turn.acknowledge(
        const ToolCallSucceeded(
          callId: 'a',
          toolName: 'other',
          content: 'refuse',
        ),
      ),
      isA<WriteConflict>(),
    );
    final first = turn.acknowledge(_answer('a'));
    final duplicate = turn.acknowledge(_answer('a'));
    expect(await first, isA<Committed>());
    expect(await duplicate, isA<WriteConflict>());
    expect(await turn.admit([_message('steer')]), isA<WriteConflict>());
    expect(
      await turn.seal([_message('new', role: Role.assistant)]),
      isA<WriteConflict>(),
    );
    expect(await turn.finish(HistoryOutcome.completed), isA<WriteConflict>());
    await turn.acknowledge(_answer('b'));
    expect(await turn.join(), isA<Committed>());
    expect(history().transcript.entries.last.name, 'shell');
    expect(await turn.join(), isA<WriteConflict>());
    expect(
      await turn.finish(
        HistoryOutcome.completed,
        entries: [_message('done', role: Role.assistant)],
      ),
      isA<Committed>(),
    );
  });

  test('consent covers a subset and excludes a replacement job', () async {
    final turn = await begin('ask');
    final op = history().position!.id!;
    await turn.finish(HistoryOutcome.completed);
    final target = session.targets.single;
    LiveReservation work(String id) =>
        LiveReservation(id: id, dependencies: {op});
    expect(session.register(work('first')), isTrue);
    expect(session.register(work('first')), isFalse);
    expect(
      session.register(
        LiveReservation(id: 'invalid', dependencies: {'missing'}),
      ),
      isFalse,
    );
    final old = await session.rewindTo(target) as RewindConfirmation;
    expect(session.authorized('first'), isTrue);
    session.release('first');
    expect(session.register(work('replacement')), isTrue);
    expect(session.register(work('other')), isTrue);
    final current =
        await session.rewindTo(target, confirmed: old) as RewindConfirmation;
    expect(current.work, {'replacement', 'other'});
    expect(current.agents, 0);
    expect(current.jobs, 2);
    session.release('other');
    final saving = Completer<CommitResult>();
    when(() => store.commit(any())).thenAnswer((_) => saving.future);
    final pending = session.rewindTo(target, confirmed: current);
    expect(session.register(work('late')), isFalse);
    expect(session.canDispatch, isFalse);
    saving.complete(const Committed());
    final done = await pending as Rewound;
    expect(done.revoked, {'replacement'});
    expect(session.authorized('replacement'), isFalse);
    expect(session.register(work('replacement')), isFalse);
  });

  test('unknown rewind pauses grants until durable reconciliation', () async {
    final turn = await begin('go');
    final work = LiveReservation(
      id: 'job',
      dependencies: {history().position!.id!},
    );
    session.register(work);
    await turn.finish(HistoryOutcome.completed);
    final target = session.targets.single;
    final warning = await session.rewindTo(target) as RewindConfirmation;
    when(
      () => store.commit(any()),
    ).thenAnswer((_) async => const RolledBack('disk'));
    expect(
      await session.rewindTo(target, confirmed: warning),
      isA<RewindSaveFailed>(),
    );
    expect(session.authorized('job'), isTrue);
    expect(session.selected.value.draft, isNull);
    when(
      () => store.commit(any()),
    ).thenAnswer((_) async => const CommitUnknown('lost'));
    expect(
      await session.rewindTo(target, confirmed: warning),
      isA<RewindSaveFailed>(),
    );
    expect(session.hasOutstandingWrites, isTrue);
    expect(session.authorized('job'), isFalse);
    expect(await session.close(), isFalse);
    expect(await session.discardDraft('bogus'), isA<WriteConflict>());
    expect(
      await session.deliver('p', message: _ready, producerId: 'bad'),
      isA<WriteConflict>(),
    );
    when(
      () => store.reconcile(any()),
    ).thenAnswer((_) async => const Committed());
    expect(await session.reconcile(), isA<Committed>());
    expect(session.hasOutstandingWrites, isFalse);
    expect(session.authorized('job'), isFalse);
    expect(session.selected.value.draft, isNotNull);
  });

  test(
    'an uncertain admission resumes its original response exactly once',
    () async {
      when(
        () => store.commit(any()),
      ).thenAnswer((_) async => const CommitUnknown('lost'));
      final input = begin('hello');
      await session.needsSave.firstWhere((pending) => pending);
      final pending = session.pendingSaves.value;
      expect(pending.uncertainId, pending.ids.single);
      expect(pending.affects('alice'), isTrue);
      expect(history().isEmpty, isTrue);
      when(
        () => store.reconcile(any()),
      ).thenAnswer((_) async => const Committed());
      expect(await session.retryPending(), isTrue);
      final turn = await input;
      expect(turn.current, isTrue);
      expect(history().position!.responseId, turn.responseId);
      verify(() => store.commit(any())).called(1);
    },
  );

  test(
    'each failed sibling waits for its own receipt in reverse order',
    () async {
      final turn = await begin('work');
      await turn.seal([
        _calls(['left', 'right']),
      ]);
      when(
        () => store.commit(any()),
      ).thenAnswer((_) async => const RolledBack('disk'));
      final first = turn.acknowledge(_answer('left')).settledWrite();
      final second = turn.acknowledge(_answer('right')).settledWrite();
      await session.settled;
      final pending = session.failedWriteIds.toList();
      expect(pending, hasLength(2));
      when(
        () => store.commit(any()),
      ).thenAnswer((_) async => const Committed());
      await session.retrySave(pending.last);
      expect(await second, isA<Committed>());
      expect(session.failedWriteIds, {pending.first});
      expect(await turn.join(), isA<WriteConflict>());
      await session.retrySave(pending.first);
      expect(await first, isA<Committed>());
      expect(await turn.join(), isA<Committed>());
      expect(_responses(history()).map((answer) => answer.callId), [
        'left',
        'right',
      ]);
    },
  );

  test('queued evidence resumes after its sibling reconciles', () async {
    final turn = await begin('work');
    await turn.seal([
      _calls(['left', 'right']),
    ]);
    when(
      () => store.commit(any()),
    ).thenAnswer((_) async => const CommitUnknown('lost'));
    final first = turn.acknowledge(_answer('left')).settledWrite();
    final second = turn.acknowledge(_answer('right')).settledWrite();
    await session.settled;
    expect(turn.canLaunch, isFalse);
    when(
      () => store.reconcile(any()),
    ).thenAnswer((_) async => const Committed());
    when(() => store.commit(any())).thenAnswer((_) async => const Committed());
    await session.retryPending();
    expect(await first, isA<Committed>());
    expect(await second, isA<Committed>());
    expect(await turn.join(), isA<Committed>());
  });

  test('a retained worker settles after a lost rewind reply', () async {
    final worker = await begin('independent', agent: 'alice', assignment: 'A');
    final primary = await begin('later');
    await primary.finish(HistoryOutcome.completed);
    when(
      () => store.commit(any()),
    ).thenAnswer((_) async => const CommitUnknown('lost'));
    final observed = session.rewinds.first;
    expect(
      await session.rewindTo(session.targets.single),
      isA<RewindSaveFailed>(),
    );
    final finished = worker.finish(HistoryOutcome.completed);
    expect(worker.canLaunch, isFalse);
    when(
      () => store.reconcile(any()),
    ).thenAnswer((_) async => const Committed());
    when(() => store.commit(any())).thenAnswer((_) async => const Committed());
    await session.retryPending();
    expect((await observed).draft, same(session.selected.value.draft));
    expect(await finished, isA<Committed>());
    expect(history('alice').position!.outcome, HistoryOutcome.completed);
  });

  test('failed required writes retry only their own payload', () async {
    final turn = await begin('go');
    when(
      () => store.commit(any()),
    ).thenAnswer((_) async => const RolledBack('disk'));
    expect(await turn.finish(HistoryOutcome.completed), isA<RolledBack>());
    final id = session.failedWriteIds.single;
    expect(await session.close(), isFalse);
    when(() => store.commit(any())).thenAnswer((_) async => const Committed());
    expect(await session.retrySave(id), isA<Committed>());
    expect(history().position!.outcome, HistoryOutcome.completed);
    expect(await session.close(), isTrue);
  });

  test('a failed draft admission keeps the draft and its input', () async {
    final turn = await begin('go');
    await turn.finish(HistoryOutcome.completed);
    final cut = await rewind();
    when(
      () => store.commit(any()),
    ).thenAnswer((_) async => const RolledBack('disk'));
    expect(
      await session.beginTurn(
        agentId: 'p',
        draftId: cut.draft.id,
        messages: [_message('go')],
      ),
      isA<AdmissionFailed>(),
    );
    expect(session.selected.value.draft, same(cut.draft));
    expect(history().isEmpty, isTrue);
  });

  test(
    'worker progress does not invalidate a valid primary submission',
    () async {
      final alice = await begin('work', agent: 'alice', assignment: 'A');
      final progress = alice.seal([_message('ready', role: Role.assistant)]);
      final submission = session.beginTurn(
        agentId: 'p',
        messages: [_message('hello')],
      );
      expect(await progress, isA<Committed>());
      expect(await submission, isA<TurnAdmitted>());
      final prior = writes[writes.length - 2].revision.id;
      final admitted = writes.last.revision.changes.single as PositionChanged;
      expect(admitted.admission!.preRevisionId, prior);
    },
  );
}

MessageEntry _message(
  String text, {
  Role role = Role.user,
  MessageOrigin origin = MessageOrigin.written,
  List<TranscriptBlock>? blocks,
}) {
  final id = TranscriptEntryId.v7();
  return MessageEntry(
    id: id.value.uuid,
    timestamp: _now,
    origin: origin,
    responseId: 0,
    entry: TranscriptEntry(
      id: id,
      role: role,
      blocks:
          blocks ??
          [TranscriptParagraphBlock(id: TranscriptBlockId.v7(), text: text)],
    ),
  );
}

MessageEntry _calls(List<String> names, {String toolName = 'shell'}) =>
    _message(
      '',
      role: Role.assistant,
      blocks: [
        for (final name in names)
          TranscriptToolCallBlock(
            id: TranscriptBlockId.v7(),
            toolCall: ToolCallDefault(
              id: name,
              name: toolName,
              arguments: const {},
            ),
            stat: BlockStat(startedAt: _now, endedAt: _now),
          ),
      ],
    );

ToolCallResponse _answer(String name) =>
    ToolCallSucceeded(callId: name, toolName: 'shell', content: 'ok');

List<ToolCallResponse> _responses(AgentJournal journal) => [
  for (final entry in journal.transcript.entries)
    for (final block in entry.toolResponseBlocks) block.response,
];

const _ready = AgentMessage(
  from: 'alice',
  name: AgentName('ALICE'),
  body: TextBody('Ready'),
);
