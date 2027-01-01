import 'dart:async';

import 'package:agentic_session/agentic_session.dart';
import 'package:conversation_protocol/conversation_protocol.dart';
import 'package:mocktail/mocktail.dart';
import 'package:test/test.dart';
import 'package:tool_protocol/tool_protocol.dart';

import '../agent/agent_test_support.dart';

final _time = DateTime.utc(2025);

AgentJournal _journal(List<ConversationEntry> entries) => AgentJournal(
  restoredSession(entries: entries),
  primaryAgentSessionId,
  TranscriptId.v7(),
);

void main() {
  setUpAll(registerFallbacks);

  test(
    'open instances have separate identities even for the same save',
    () async {
      final initial = restoredSession();
      final first = openTestSession(MockConversationStore(), initial: initial);
      final second = openTestSession(MockConversationStore(), initial: initial);
      addTearDown(first.close);
      addTearDown(second.close);
      expect(first.id, second.id);
      expect(first.openId, isNot(second.openId));
      expect(
        first.journal(first.primaryId).transcript.id,
        isNot(second.journal(second.primaryId).transcript.id),
      );
    },
  );

  test('a saved worker can have a position before any message', () {
    final journal = AgentJournal(
      restoredSession(agentId: 'worker'),
      'worker',
      TranscriptId.v7(),
    );
    expect(journal.position, isNotNull);
    expect(journal.isEmpty, isTrue);
    expect(journal.entries, isEmpty);
  });

  test('preserves agent identity, message order and response grouping', () {
    final journal = _journal([
      msgUser('hello'),
      msgAsst('hi'),
      msgUser('again', responseId: 7),
    ]);
    expect(journal.conversationId, '101');
    expect(journal.agentId, primaryAgentSessionId);
    expect(journal.workingDirectory, '/work');
    expect(journal.createdAt, _time);
    expect(journal.updatedAt, _time);
    expect(journal.transcript.entries.map((row) => row.role), [
      Role.user,
      Role.assistant,
      Role.user,
    ]);
    expect(rowsOf(journal.timeline.items).map((row) => row.text), [
      'hello',
      'hi',
      'again',
    ]);
    expect(
      journal.entries.whereType<MessageEntry>().map((row) => row.responseId),
      [0, 0, 1],
    );
    expect(journal.group('response-7'), 1);
    expect(journal.group('unseen'), journal.entries.length);
    expect(journal.entries.clear, throwsUnsupportedError);
    expect(journal.transcript.entries.clear, throwsUnsupportedError);
  });

  test(
    'a captured journal stays pinned until and after the next write',
    () async {
      final store = MockConversationStore();
      final gate = Completer<CommitResult>();
      when(() => store.commit(any())).thenAnswer((_) => gate.future);
      final session = openTestSession(store);
      addTearDown(session.close);
      addTearDown(() {
        if (!gate.isCompleted) gate.complete(const Committed());
      });
      final before = session.journal(primaryAgentSessionId);
      expect(before.isEmpty, isTrue);
      final writing = session.beginTurn(
        agentId: primaryAgentSessionId,
        messages: [msgUser('hello')],
      );
      await pump();
      expect(session.journal(primaryAgentSessionId).entries, isEmpty);
      verify(() => store.commit(any())).called(1);
      gate.complete(const Committed());
      final turn = (await writing as TurnAdmitted).turn;
      final after = session.journal(primaryAgentSessionId);
      expect(before.entries, isEmpty);
      expect(after.transcript.id, before.transcript.id);
      expect(
        after.transcript.revision,
        greaterThan(before.transcript.revision),
      );
      expect(after.entries, hasLength(1));
      await turn.finish(HistoryOutcome.completed, entries: [msgAsst('hi')]);
      expect(after.entries, hasLength(1));
      expect(session.journal(primaryAgentSessionId).entries, hasLength(2));
    },
  );

  test('keeps UI-only entries out of the prompt transcript', () {
    // The backgrounded-job row belongs here: the model was already told the
    // command is still going, in the call's own response.
    final transcript = _journal([
      NoticeEntry(id: 'notice', timestamp: _time, text: 'welcome'),
      ModelChangeEntry(
        id: 'model',
        timestamp: _time,
        modelId: 'm',
        displayName: 'M',
        contextSize: 1,
        provider: 'p',
      ),
      JobRunningInBackgroundEntry(
        id: 'job',
        timestamp: _time,
        job: const JobRunningInBackground(
          identity: ToolCallIdentity(
            conversationId: 'conversation',
            agentId: 'agent',
            responseId: 'r',
            callId: 'call-1',
          ),
          toolName: 'bash',
        ),
      ),
    ]);

    expect(transcript.transcript.entries, isEmpty);
    expect(transcript.timeline.items, hasLength(3));
  });

  test('folds delivered job reports into automated user context', () {
    final transcript = _journal([
      JobReportEntry(
        id: nextEid(),
        timestamp: _time,
        responseId: 2,
        reports: const [
          DeliveredJobReport(
            identity: ToolCallIdentity(
              conversationId: 'conversation',
              agentId: 'agent',
              responseId: 'r',
              callId: 'call',
            ),
            toolName: 'shell',
            succeeded: true,
            body: 'done',
          ),
        ],
      ),
    ]);

    final entry = transcript.transcript.entries.single;
    expect(entry.role, Role.user);
    final text = (entry.blocks.single as TranscriptParagraphBlock).text;
    expect(text, contains('<job id="call"'));
    expect(text, isNot(contains('<pending>')));
  });

  test('folds delivered agent messages into automated user context', () {
    final transcript = _journal([
      AgentMessageEntry(
        id: '0199a0f0-0000-7000-8000-000000000001',
        timestamp: _time,
        responseId: 2,
        messages: const [
          AgentMessage(
            from: 'call',
            name: AgentName('RSRCH'),
            body: SettledBody(RunStopped()),
          ),
        ],
      ),
    ]);

    final entry = transcript.transcript.entries.single;
    expect(entry.role, Role.user);
    final text = (entry.blocks.single as TranscriptParagraphBlock).text;
    expect(text, contains('<agent_message from="RSRCH"'));
    expect(text, contains('status="stopped"'));
  });

  test('memoizes a system summary checkpoint in the prompt transcript', () {
    final transcript = _journal([
      CompactionEntry(
        id: nextEid(),
        timestamp: _time,
        tokensBefore: 10,
        summary: 'remember this',
      ),
    ]);

    final first = transcript.transcript.entries.single;
    final second = transcript.transcript.entries.single;
    expect(first.role, Role.system);
    expect(first, same(second));
    expect(first.blocks.single.toString(), contains('remember this'));
  });

  group('hasFoldableHistory', () {
    test('empty history and display rows do not require folding', () {
      expect(_journal([]).hasFoldableHistory, isFalse);
      expect(
        _journal([
          NoticeEntry(id: nextEid(), timestamp: _time, text: 'welcome'),
        ]).hasFoldableHistory,
        isFalse,
      );
    });

    test(
      'only a message following the latest checkpoint enables another fold',
      () {
        final entries = [
          msgUser('hello'),
          CompactionEntry(
            id: nextEid(),
            timestamp: _time,
            summary: 'Said hello.',
            tokensBefore: 10,
          ),
        ];
        final folded = _journal(entries);
        expect(folded.hasFoldableHistory, isFalse);
        final later = _journal([...entries, msgUser('more')]);
        expect(later.hasFoldableHistory, isTrue);
        expect(later.transcript.entries[1], folded.transcript.entries[1]);
      },
    );
  });
}
