import 'package:agentic_session/agentic_session.dart';
import 'package:conversation_protocol/conversation_protocol.dart';
import 'package:test/test.dart';

void main() {
  test('verification updates one unread report in its arrival slot', () {
    final revision = _root.append(
      id: 'verified',
      operations: [
        _report('unknown', unknown: true),
        _report('other', call: 'other'),
        _report('peer', sender: 'peer'),
        _report('duplicate', unknown: true),
        _report('verified'),
        _report('already verified'),
      ],
    );
    expect(revision.waiting('primary').map((item) => item.id), [
      'verified',
      'other',
      'peer',
    ]);
    expect(revision.waiting('peer'), isEmpty);
  });

  for (final late in [false, true]) {
    test(
      'verification cannot redeliver the admitted observation, late=$late',
      () {
        final revision = _root.append(
          id: 'later',
          operations: [
            _report('unknown', unknown: true),
            if (!late) _report('verified'),
            PositionChanged(
              id: 'input',
              agentId: 'primary',
              previousId: null,
              admission: Admission(
                preRevisionId: 'before',
                consumed: {'unknown'},
              ),
            ),
            if (late) _report('verified'),
          ],
        );
        expect(revision.waiting('primary'), isEmpty);
        final reports = revision.operations.whereType<ReportDelivery>();
        expect(reports.map((item) => item.id), ['unknown', 'verified']);
        expect(reports.first.report.unknown, isTrue);
        expect(reports.last.report.succeeded, isTrue);
      },
    );
  }

  test('retry reuses the observed receipt after later verification', () {
    final original = PositionChanged(
      id: 'admit',
      agentId: 'primary',
      previousId: null,
      entries: const [HistoryEntry(id: 'prompt', parentId: null)],
      admission: Admission(
        preRevisionId: _root.id,
        userEntryId: 'prompt',
        consumed: {'unknown'},
      ),
      responseId: 'one',
    );
    final cut = _root.append(
      id: 'cut',
      operations: [_report('unknown', unknown: true), _report('verified')],
    );
    expect(cut.waiting('primary').single.id, 'verified');
    final retry = original.retry(id: 'next', responseId: 'two', revision: cut)!;
    expect(retry.admission!.consumed, {'unknown'});
    final retried = cut.append(id: 'retry', operations: [retry]);
    expect(retried.waiting('primary'), isEmpty);
  });

  test('retry reuses input, never the response or the earlier target', () {
    final original = PositionChanged(
      id: 'admit',
      agentId: 'primary',
      previousId: null,
      entries: const [HistoryEntry(id: 'prompt', parentId: null)],
      admission: Admission(preRevisionId: _root.id, userEntryId: 'prompt'),
      responseId: 'one',
    );
    final first = _root.append(
      id: 'first',
      operations: [original, _failure('one', 'admit')],
    );
    final stale = _targets(first).single;
    final cut = _plan(first, stale)!.revision;
    expect(cut.parentId, 'root');
    expect(cut.positions['primary']!.id, isNull);
    expect(cut.operations, isEmpty);
    expect(
      original.retry(id: 'next', responseId: 'one', revision: cut),
      isNull,
    );
    expect(
      original.retry(id: 'next', responseId: 'two', revision: first),
      isNull,
    );
    final next = original.retry(id: 'next', responseId: 'two', revision: cut)!;
    final second = cut.append(
      id: 'second',
      operations: [next, _failure('two', 'next')],
    );
    expect(second.version, 3);
    expect(next.admission!.preRevisionId, cut.id);
    expect(next.entries.single, same(original.entries.single));
    expect(first.positions['primary']!.responseId, 'one');
    final reopened = SessionRevision(
      id: 'second',
      version: second.version,
      primaryId: 'primary',
      operations: second.operations.map(
        (op) => HistoryOperationMapper.fromJson(op.toJson()),
      ),
    );
    final tip = reopened.positions['primary']!;
    expect(tip.admissionId, 'next');
    expect(tip.responseId, 'two');
    expect(tip.headId, 'prompt');
    expect(tip.outcome, HistoryOutcome.failed);
    expect(_plan(reopened, stale), isNull);
    final current = _targets(reopened).single;
    expect(_plan(reopened, current, openId: 'later'), isNull);
    expect(_plan(reopened, current, sessionId: 'other'), isNull);
    expect(_plan(reopened, current)!.revision.parentId, cut.id);
  });

  test('only the first prompt at a breakpoint rewinds the response', () {
    final first = _root.append(
      id: 'steps',
      operations: [
        PositionChanged(
          id: 'opening',
          agentId: 'primary',
          previousId: null,
          responseId: 'one',
          admission: Admission(preRevisionId: 'root'),
          entries: const [HistoryEntry(id: 'report', parentId: null)],
        ),
        PositionChanged(
          id: 'request',
          agentId: 'primary',
          previousId: 'opening',
          calls: ['call'],
          entries: const [HistoryEntry(id: 'assistant', parentId: 'report')],
        ),
        CallEvidence(
          id: 'shell',
          agentId: 'primary',
          stepId: 'request',
          response: const ToolCallSucceeded(
            callId: 'call',
            toolName: 'bash',
            content: 'ok',
          ),
        ),
        PositionChanged(
          id: 'exchange',
          agentId: 'primary',
          previousId: 'request',
          entries: const [
            HistoryEntry(
              id: 'result',
              parentId: 'assistant',
              callId: 'call',
              evidenceId: 'shell',
            ),
          ],
        ),
        MessageDelivery(
          id: 'receipt',
          agentId: 'primary',
          message: const AgentMessage(
            from: 'primary',
            name: AgentName('Agent'),
            body: TextBody('receipt'),
          ),
          producerId: 'shell',
          recipientId: 'primary',
        ),
      ],
    );
    final source = first.append(
      id: 'prompts',
      operations: [
        PositionChanged(
          id: 'initial',
          agentId: 'primary',
          previousId: 'exchange',
          responseId: 'one',
          admission: Admission(
            preRevisionId: first.id,
            userEntryId: 'user',
            consumed: {'receipt'},
          ),
          entries: const [
            HistoryEntry(id: 'message', parentId: 'result'),
            HistoryEntry(id: 'user', parentId: 'message'),
          ],
        ),
        PositionChanged(
          id: 'later',
          agentId: 'primary',
          previousId: 'initial',
          responseId: 'one',
          admission: Admission(preRevisionId: 'later', userEntryId: 'steer'),
          entries: const [HistoryEntry(id: 'steer', parentId: 'user')],
        ),
      ],
    );
    expect(source.waiting('primary'), isEmpty);
    const later = RewindTarget(
      sessionId: 'session',
      openId: 'open',
      responseId: 'one',
      admissionId: 'later',
      entryId: 'steer',
    );
    expect(_plan(source, later), isNull);
    final plan = _plan(source, _targets(source).single)!;
    final cut = plan.revision;
    final position = cut.positions['primary']!;
    expect(position.outcome, HistoryOutcome.interrupted);
    expect(position.headId, 'result');
    expect(cut.waiting('primary').single.id, 'receipt');
    expect(cut.operations.whereType<CallEvidence>().single.id, 'shell');
    final advanced = cut.append(
      id: 'updated',
      operations: [
        MessageDelivery(
          id: 'new',
          agentId: 'primary',
          message: const AgentMessage(
            from: 'primary',
            name: AgentName('Agent'),
            body: TextBody('new'),
          ),
          producerId: 'shell',
          recipientId: 'primary',
        ),
      ],
    );
    final retry = plan.admission.retry(
      id: 'retry',
      responseId: 'two',
      revision: advanced,
    )!;
    final next = advanced.append(id: 'next', operations: [retry]);
    expect(next.waiting('primary').single.id, 'new');
    expect(next.positions['primary']!.responseId, 'two');
    expect(retry.previousId, position.id);
    expect(retry.entries.map((entry) => entry.id), ['message', 'user']);
    expect(_plan(next, _targets(next).single)!.revision.parentId, 'updated');
  });

  test('standalone compaction has a checkpoint and no prompt', () {
    final revision = _root.append(
      id: 'compaction',
      operations: [
        PositionChanged(
          agentId: 'primary',
          previousId: null,
          id: 'summary',
          responseId: 'attempt',
          outcome: HistoryOutcome.completed,
          entries: const [HistoryEntry(id: 'checkpoint', parentId: null)],
        ),
      ],
    );
    final position = revision.positions['primary']!;
    expect(position.headId, 'checkpoint');
    expect(position.admissionId, isNull);
    expect(position.responseId, 'attempt');
    expect(_targets(revision), isEmpty);
  });
}

final _root = SessionRevision(
  id: 'root',
  version: 0,
  primaryId: 'primary',
  operations: const [],
);

PositionChanged _failure(String response, String admission) => PositionChanged(
  id: 'failure-$response',
  agentId: 'primary',
  previousId: admission,
  outcome: HistoryOutcome.failed,
);

Iterable<RewindTarget> _targets(SessionRevision revision) =>
    revision.targets(openId: 'open', sessionId: 'session');

RewindPlan? _plan(
  SessionRevision revision,
  RewindTarget target, {
  String openId = 'open',
  String sessionId = 'session',
}) => revision.rewind(
  target: target,
  sessionId: sessionId,
  openId: openId,
  revisionId: 'revision-${revision.version + 1}',
  newId: () => 'interrupted-${revision.version}',
);

ReportDelivery _report(
  String id, {
  bool unknown = false,
  String call = 'job',
  String sender = 'primary',
}) => ReportDelivery(
  id: id,
  agentId: sender,
  recipientId: 'primary',
  producerId: 'origin-$sender-$call',
  report: DeliveredJobReport(
    identity: ToolCallIdentity(
      conversationId: 'conversation',
      agentId: 'agent',
      responseId: 'r',
      callId: call,
    ),
    toolName: 'shell',
    succeeded: !unknown,
    unknown: unknown,
    body: unknown ? 'No recorded result' : 'done',
  ),
);
