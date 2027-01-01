import 'package:agentic_session/agentic_session.dart';
import 'package:conversation_protocol/conversation_protocol.dart';
import 'package:test/test.dart';

void main() {
  test(
    'independent dictation survives while a dependent read displaces a call',
    () {
      final session = _revision([
        _input,
        PositionChanged(
          id: 'dictated',
          agentId: 'voice',
          previousId: null,
          outcome: HistoryOutcome.completed,
        ),
      ]);
      final participant = LiveReservation(
        id: 'call',
        participantId: 'voice',
        dependencies: {},
      );
      final retained = _rewind(session, [participant]);
      expect(retained.displacedWork, isEmpty);
      expect(retained.revision.positions['voice']!.id, 'dictated');

      final updated = session.append(
        id: 'after-reading',
        operations: [
          PositionChanged(
            id: 'read',
            agentId: 'voice',
            previousId: 'dictated',
            dependencies: {'input'},
            outcome: HistoryOutcome.completed,
          ),
        ],
      );
      final displaced = _rewind(updated, [participant]);
      expect(displaced.displacedWork, {'call'});
      expect(displaced.revision.positions['voice']!.id, 'dictated');
    },
  );

  for (final reverse in [false, true]) {
    test('repairs only changed placements, reverse callbacks: $reverse', () {
      final refusal = CallEvidence(
        id: 'lost',
        agentId: 'alice',
        stepId: 'step',
        response: const ToolCallSucceeded(
          callId: 'A',
          toolName: 'bash',
          content: 'ok',
        ),
        dependencies: {'stop'},
        artifact: 'private',
        readableBytes: 99,
      );
      final shell = CallEvidence(
        id: 'saved',
        agentId: 'alice',
        stepId: 'step',
        response: const ToolCallInBackground(
          callId: 'B',
          toolName: 'bash',
          content: 'ok',
        ),
        artifact: 'recording',
        readableBytes: 42,
      );
      final original = _revision([
        _worker,
        _input,
        _step,
        HistoryEffect(id: 'stop', agentId: 'primary', originId: 'input'),
        ...reverse ? [shell, refusal] : [refusal, shell],
        _join,
        PositionChanged(
          id: 'next',
          agentId: 'alice',
          previousId: 'join',
          outcome: HistoryOutcome.completed,
        ),
        HistoryEffect(id: 'receipt', agentId: 'alice', originId: 'saved'),
        HistoryEffect(id: 'readJoin', agentId: 'bob', originId: 'join'),
        HistoryEffect(id: 'readB', agentId: 'bob', originId: 'saved'),
      ]);
      final plan = _rewind(_reopen(original));
      final selected = plan.revision;
      expect(selected.parentId, 'before');
      expect(selected.sourceId, 'source');
      expect(selected.version, 8);
      expect(plan.displacedWork, isEmpty);
      expect(plan.interruptedAssignments, {'assignment'});
      final evidence = selected.operations.whereType<CallEvidence>().single;
      expect(evidence.callId, 'B');
      expect(evidence.artifact, 'recording');
      expect(evidence.readableBytes, 42);
      expect(evidence.handoff, isTrue);
      final repair = selected.changes.last as PositionChanged;
      expect(selected.changes.map((op) => op.id), [
        'step',
        'saved',
        'receipt',
        'readB',
        repair.id,
      ]);
      expect(repair.outcome, HistoryOutcome.interrupted);
      expect(repair.entries.map((reply) => reply.callId), ['A', 'B']);
      final first = repair.entries.first;
      final last = repair.entries.last;
      expect(first.parentId, 'assistant');
      expect(first.evidenceId, isNull);
      expect(first.id, isNot('A-entry'));
      expect(last.parentId, first.id);
      expect(last.evidenceId, 'saved');
      expect(last.id, isNot('B-entry'));
      expect(selected.positions['alice']!.headId, last.id);
      expect(_join.entries.last.parentId, 'A-entry');
      expect(original.positions['alice']!.headId, 'B-entry');

      final retry = _reopen(selected).append(
        id: 'retry',
        operations: [
          plan.admission.retry(
            id: 'retry-input',
            responseId: 'retry-response',
            revision: selected,
          )!,
        ],
      );
      final again = _rewind(retry).revision;
      expect(again.operations.whereType<CallEvidence>().single.id, 'saved');
      expect(again.positions['alice']!.headId, last.id);
      expect(again.changes, isEmpty);
    });
  }

  test('keeps the unchanged prefix of the join', () {
    final source = _revision([
      _worker,
      _step,
      _input,
      CallEvidence(
        id: 'lost',
        agentId: 'alice',
        stepId: 'step',
        response: const ToolCallSucceeded(
          callId: 'A',
          toolName: 'bash',
          content: 'ok',
        ),
      ),
      CallEvidence(
        id: 'saved',
        agentId: 'alice',
        stepId: 'step',
        response: const ToolCallSucceeded(
          callId: 'B',
          toolName: 'bash',
          content: 'ok',
        ),
        dependencies: {'input'},
      ),
      _join,
    ]);
    final change = _rewind(source).revision.changes.last as PositionChanged;
    expect(change.entries.first, same(_join.entries.first));
    expect(change.entries.last.parentId, 'A-entry');
    expect(change.entries.last.evidenceId, isNull);
  });

  test('a partial join retains its handoff and excludes later reads', () {
    final source = _revision([
      _worker,
      _step,
      _input,
      CallEvidence(
        id: 'handoff',
        agentId: 'alice',
        stepId: 'step',
        response: const ToolCallInBackground(
          callId: 'B',
          toolName: 'bash',
          content: 'ok',
        ),
      ),
      HistoryEffect(
        id: 'displaced',
        agentId: 'alice',
        originId: 'step',
        dependencies: {'input'},
      ),
      HistoryEffect(
        id: 'dependent',
        agentId: 'bob',
        originId: 'handoff',
        dependencies: {'displaced'},
      ),
    ]);
    final plan = _rewind(source, [
      LiveReservation(
        id: 'A',
        dependencies: {'displaced'},
        foregroundStepId: 'step',
      ),
      LiveReservation(id: 'job', dependencies: {'handoff'}),
      LiveReservation(id: 'peer', dependencies: {'dependent'}),
    ]);
    expect(plan.displacedWork, {'A', 'peer'});
    final repair = plan.revision.changes.last as PositionChanged;
    expect(repair.entries.map((e) => e.evidenceId), [null, 'handoff']);
    expect(plan.revision.operations.whereType<HistoryEffect>(), isEmpty);
  });

  test('losing a foreground wait closes its whole pending join', () {
    final source = _revision([
      _worker,
      _step,
      _input,
      HistoryEffect(id: 'launch', agentId: 'alice', originId: 'step'),
    ]);
    final plan = _rewind(source, [
      LiveReservation(
        id: 'A',
        dependencies: {'input'},
        foregroundStepId: 'step',
      ),
      LiveReservation(
        id: 'B',
        dependencies: {'launch'},
        foregroundStepId: 'step',
      ),
      LiveReservation(
        id: 'assignment',
        assignmentId: 'assignment',
        dependencies: {'start'},
      ),
      LiveReservation(id: 'job', dependencies: {'launch'}),
      LiveReservation(id: 'voice', dependencies: {'input'}),
    ]);
    expect(plan.displacedWork, {'A', 'B', 'assignment', 'voice'});
    final repair = plan.revision.changes.last as PositionChanged;
    expect(repair.entries.map((reply) => reply.evidenceId), [null, null]);
    expect(repair.outcome, HistoryOutcome.interrupted);
  });

  for (final consumed in [false, true]) {
    test('dependencies begin on admission, consumed: $consumed', () {
      final source = _revision([
        _worker,
        MessageDelivery(
          id: 'M1',
          agentId: 'alice',
          message: const AgentMessage(
            from: 'alice',
            name: AgentName('Agent'),
            body: TextBody('M1'),
          ),
          producerId: 'start',
          recipientId: 'primary',
        ),
        _input,
        MessageDelivery(
          id: 'instruction',
          agentId: 'primary',
          message: const AgentMessage(
            from: 'primary',
            name: AgentName('Agent'),
            body: TextBody('instruction'),
          ),
          producerId: 'input',
          recipientId: 'alice',
        ),
        PositionChanged(
          agentId: 'alice',
          id: 'answer',
          previousId: 'start',
          admission: Admission(
            preRevisionId: 'incoming',
            consumed: {if (consumed) 'instruction'},
          ),
          outcome: HistoryOutcome.completed,
        ),
        MessageDelivery(
          id: 'M2',
          agentId: 'alice',
          message: const AgentMessage(
            from: 'alice',
            name: AgentName('Agent'),
            body: TextBody('M2'),
          ),
          producerId: 'answer',
          recipientId: 'bob',
        ),
        PositionChanged(
          id: 'read',
          agentId: 'bob',
          previousId: null,
          admission: Admission(preRevisionId: 'later', consumed: {'M2'}),
        ),
      ]);
      final selected = _rewind(source).revision;
      expect(selected.waiting('alice'), isEmpty);
      expect(selected.waiting('primary').single.id, 'M1');
      expect(selected.waiting('bob'), isEmpty);
      expect(
        selected.positions['alice']!.outcome,
        consumed ? HistoryOutcome.interrupted : HistoryOutcome.completed,
      );
      expect(selected.positions.containsKey('bob'), !consumed);
    });
  }

  for (final continuation in [true, false]) {
    test(
      'cuts interrupt only the same assignment: $continuation',
      () {
        final source = _revision([
          _worker,
          PositionChanged(
            id: 'first',
            agentId: 'alice',
            previousId: 'start',
            assignmentId: 'assignment',
            outcome: HistoryOutcome.completed,
          ),
          _input,
          PositionChanged(
            id: 'next',
            agentId: 'alice',
            previousId: 'first',
            assignmentId: continuation ? 'assignment' : 'other',
            dependencies: {'input'},
          ),
        ]);
        final plan = _rewind(source, [
          LiveReservation(
            id: 'run',
            assignmentId: 'assignment',
            dependencies: {'start'},
          ),
        ]);
        expect(
          plan.revision.positions['alice']!.outcome,
          continuation ? HistoryOutcome.interrupted : HistoryOutcome.completed,
        );
        expect(
          plan.interruptedAssignments,
          continuation ? {'assignment'} : isEmpty,
        );
        expect(plan.displacedWork, continuation ? {'run'} : isEmpty);
      },
    );
  }

  for (final released in [false, true]) {
    test('a displaced stop cannot resurrect work, released: $released', () {
      final source = _revision([
        _worker,
        _input,
        _stop,
        if (released) ...[
          PositionChanged(
            id: 'released',
            agentId: 'alice',
            previousId: 'stop',
            outcome: HistoryOutcome.stopped,
          ),
          MessageDelivery(
            id: 'notice',
            agentId: 'alice',
            message: const AgentMessage(
              from: 'alice',
              name: AgentName('Agent'),
              body: TextBody('notice'),
            ),
            producerId: 'released',
            recipientId: 'primary',
          ),
        ],
      ]);
      final plan = _rewind(source);
      expect(plan.interruptedAssignments, {'assignment'});
      expect(plan.revision.waiting('primary'), isEmpty);
      expect(
        plan.revision.positions['alice']!.outcome,
        HistoryOutcome.interrupted,
      );
    });
  }
}

final _worker = PositionChanged(
  id: 'start',
  agentId: 'alice',
  assignmentId: 'assignment',
  previousId: null,
);

final _input = PositionChanged(
  id: 'input',
  agentId: 'primary',
  previousId: null,
  admission: Admission(preRevisionId: 'before', userEntryId: 'message'),
  responseId: 'response',
  entries: const [HistoryEntry(id: 'message', parentId: null)],
);

final _stop = PositionChanged(
  agentId: 'alice',
  id: 'stop',
  previousId: 'start',
  outcome: HistoryOutcome.stopping,
  dependencies: {'input'},
);

final _step = PositionChanged(
  id: 'step',
  agentId: 'alice',
  previousId: 'start',
  entries: const [HistoryEntry(id: 'assistant', parentId: null)],
  calls: const ['A', 'B'],
);

final _join = PositionChanged(
  id: 'join',
  agentId: 'alice',
  previousId: 'step',
  entries: const [
    HistoryEntry(
      id: 'A-entry',
      parentId: 'assistant',
      callId: 'A',
      evidenceId: 'lost',
    ),
    HistoryEntry(
      id: 'B-entry',
      parentId: 'A-entry',
      callId: 'B',
      evidenceId: 'saved',
    ),
  ],
);

SessionRevision _revision(List<HistoryOperation> operations) => SessionRevision(
  id: 'source',
  version: 7,
  primaryId: 'primary',
  operations: operations,
);

SessionRevision _reopen(SessionRevision revision) => SessionRevision(
  id: revision.id,
  version: revision.version,
  primaryId: revision.primaryId,
  operations: revision.operations.map(
    (op) => HistoryOperationMapper.fromJson(op.toJson()),
  ),
);

RewindPlan _rewind(
  SessionRevision revision, [
  List<LiveReservation> live = const [],
]) {
  var serial = 0;
  return revision.rewind(
    target: revision.targets(openId: 'open', sessionId: 'session').single,
    sessionId: 'session',
    openId: 'open',
    revisionId: 'selection',
    newId: () => 'fresh-${serial++}',
    live: live,
  )!;
}
