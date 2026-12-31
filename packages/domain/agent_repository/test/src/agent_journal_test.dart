import 'dart:async';

import 'package:agent_repository/agent_repository.dart';
import 'package:agent_repository/src/conversation/agent_journal.dart';
import 'package:agent_repository/src/conversation/conversation_id.dart';
import 'package:clock/clock.dart';
import 'package:conversation_protocol/conversation_protocol.dart';
import 'package:mocktail/mocktail.dart';
import 'package:test/test.dart';
import 'package:tool_protocol/tool_protocol.dart';

class _MockConversationStore extends Mock implements ConversationStore {}

late _MockConversationStore _store;

AgentJournal _journal({String? conversationId}) => AgentJournal.fresh(
  agentId: 'primary',
  workingDirectory: '/work',
  store: _store,
  conversationId: conversationId,
);

final _time = DateTime.utc(2025);

MessageEntry _message(Role role, String text, {int responseId = 1}) =>
    MessageEntry(
      id: 'entry-$text',
      timestamp: _time,
      responseId: responseId,
      entry: TranscriptEntry(
        id: TranscriptEntryId.v7(),
        role: role,
        blocks: [
          TranscriptParagraphBlock(id: TranscriptBlockId.v7(), text: text),
        ],
      ),
    );

void main() {
  setUpAll(
    () => registerFallbackValue(
      AgentSessionData(
        conversationId: 'c',
        agentId: 'primary',
        workingDirectory: '/work',
        createdAt: DateTime.utc(2025),
        updatedAt: DateTime.utc(2025),
        entries: const [],
      ),
    ),
  );

  setUp(() {
    _store = _MockConversationStore();
    when(() => _store.save(any())).thenAnswer((_) async {});
  });

  test('conversations created in the same millisecond have distinct IDs', () {
    withClock(Clock.fixed(_time), () {
      final first = _journal();
      final second = _journal();
      expect(first.createdAt, second.createdAt);
      expect(first.conversationId, isNot(second.conversationId));
      expect(ConversationId.isValid(first.conversationId), isTrue);
      expect(ConversationId.isValid('1798771200000'), isTrue);
      expect(ConversationId.isValid('../${first.conversationId}'), isFalse);
      expect(ConversationId.isValid('${first.conversationId}/other'), isFalse);
    });
  });

  test(
    'creates empty and folds user and assistant messages into transcript rows',
    () {
      final transcript = _journal()
        ..append(_message(Role.user, 'hello'))
        ..append(_message(Role.assistant, 'hi'));

      expect(transcript.transcript.entries.map((entry) => entry.role), [
        Role.user,
        Role.assistant,
      ]);
      expect(
        transcript.timeline.items.whereType<MessageTimelineItem>().map(
          (item) => item.text,
        ),
        ['hello', 'hi'],
      );
    },
  );

  group('previewRewind', () {
    DeliveredJobReport report(String callId) => DeliveredJobReport(
      callId: callId,
      toolName: 'bash',
      succeeded: true,
      body: 'done',
      outstanding: 0,
    );

    MessageEntry calling(
      String id,
      List<String> callIds, {
      required int responseId,
    }) => MessageEntry(
      id: id,
      timestamp: _time,
      responseId: responseId,
      entry: TranscriptEntry(
        id: TranscriptEntryId.v7(),
        role: Role.assistant,
        blocks: [
          for (final callId in callIds)
            TranscriptToolCallBlock(
              id: TranscriptBlockId.v7(),
              stat: BlockStat(startedAt: _time, endedAt: _time),
              toolCall: ToolCallDefault(
                id: callId,
                name: 'bash',
                arguments: {},
              ),
            ),
        ],
      ),
    );

    late AgentJournal transcript;

    setUp(() async {
      transcript = _journal()
        ..append(_message(Role.user, 'hello'))
        ..append(calling('entry-calls', ['kept-call'], responseId: 1))
        ..append(_message(Role.user, 'second', responseId: 2))
        ..append(
          JobReportEntry(
            id: 'report-one',
            timestamp: _time,
            responseId: 3,
            reports: [report('kept-call')],
          ),
        )
        ..append(
          calling('entry-cut-calls', [
            'cut-call',
            'other-cut-call',
          ], responseId: 2),
        )
        ..append(
          JobReportEntry(
            id: 'report-two',
            timestamp: _time,
            responseId: 4,
            reports: [report('cut-call')],
          ),
        );
      await transcript.flush();
      clearInteractions(_store);
    });

    test('names the message and everything the cut would take', () {
      final preview = transcript.previewRewind('entry-hello')!;

      expect(preview.entryId, 'entry-hello');
      expect(preview.message, 'hello');
      expect(preview.toolCallIds, ['kept-call', 'cut-call', 'other-cut-call']);
      expect(preview.followUps.map((followUp) => followUp.source), [
        'kept-call',
        'cut-call',
      ]);
    });

    test('leaves out what comes before the message', () {
      final preview = transcript.previewRewind('entry-second')!;

      expect(preview.message, 'second');
      expect(preview.toolCallIds, ['cut-call', 'other-cut-call']);
      expect(preview.followUps.map((followUp) => followUp.source), [
        'kept-call',
        'cut-call',
      ]);
    });

    test('is null for an assistant message', () {
      expect(transcript.previewRewind('entry-calls'), isNull);
    });

    test('is null for a user message that joined a turn under way', () {
      final joined = _journal()
        ..append(_message(Role.user, 'hello'))
        ..append(_message(Role.assistant, 'hi'))
        ..append(_message(Role.user, 'and also'));

      expect(joined.previewRewind('entry-and also'), isNull);
      expect(joined.previewRewind('entry-hello'), isNotNull);
    });

    test('is null for an unknown id', () {
      expect(transcript.previewRewind('nope'), isNull);
    });

    test('does not change the history', () {
      transcript.previewRewind('entry-hello');

      expect(transcript.entries, hasLength(6));
      verifyNever(() => _store.save(any()));
    });
  });

  group('truncateBefore', () {
    late AgentJournal transcript;

    setUp(() {
      transcript = _journal(conversationId: 'c-1')
        ..append(NoticeEntry(id: 'notice', timestamp: _time, text: 'hey'))
        ..append(_message(Role.user, 'first'))
        ..append(_message(Role.assistant, 'reply'))
        ..append(_message(Role.user, 'second'));
    });

    test('keeps the entries before the id and the same identity', () {
      transcript.truncateBefore('entry-second');

      expect(transcript.conversationId, 'c-1');
      expect(transcript.agentId, 'primary');
      expect(transcript.workingDirectory, '/work');
      expect(transcript.entries.map((entry) => entry.id), [
        'notice',
        'entry-first',
        'entry-reply',
      ]);
    });

    test('empties the history when cutting before the first entry', () {
      transcript.truncateBefore('notice');

      expect(transcript.isEmpty, isTrue);
    });

    test('leaves the history alone for an unknown id', () {
      transcript.truncateBefore('nope');

      expect(transcript.entries, hasLength(4));
    });

    test('schedules a write for what is left', () async {
      transcript.truncateBefore('entry-second');
      await transcript.flush();

      final saved =
          verify(() => _store.save(captureAny())).captured.last
              as AgentSessionData;
      expect(saved.entries, hasLength(3));
    });
  });

  group('recordModelChange', () {
    ModelChangeEntry card(String id) => ModelChangeEntry(
      id: id,
      timestamp: _time,
      modelId: id,
      displayName: id,
      contextSize: 1,
      provider: 'p',
    );

    test('replaces a card already at the tail', () {
      final transcript = _journal()
        ..recordModelChange(card('first'))
        ..recordModelChange(card('second'));

      expect(transcript.entries.map((entry) => entry.id), ['second']);
    });

    test('keeps a card that follows anything else', () {
      final transcript = _journal()
        ..recordModelChange(card('first'))
        ..append(NoticeEntry(id: 'notice', timestamp: _time, text: 'hey'))
        ..recordModelChange(card('second'));

      expect(transcript.entries.map((entry) => entry.id), [
        'first',
        'notice',
        'second',
      ]);
    });
  });

  test('keeps UI-only entries out of the prompt transcript', () {
    // The backgrounded-job row belongs here: the model was already told the
    // command is still going, in the call's own response.
    final transcript = _journal()
      ..append(NoticeEntry(id: 'notice', timestamp: _time, text: 'welcome'))
      ..append(
        ModelChangeEntry(
          id: 'model',
          timestamp: _time,
          modelId: 'm',
          displayName: 'M',
          contextSize: 1,
          provider: 'p',
        ),
      )
      ..append(
        JobRunningInBackgroundEntry(
          id: 'job',
          timestamp: _time,
          job: const JobRunningInBackground(
            conversationId: 'conversation',
            agentId: 'agent',
            callId: 'call-1',
            toolName: 'bash',
          ),
        ),
      );

    expect(transcript.transcript.entries, isEmpty);
    expect(transcript.timeline, hasLength(3));
  });

  test('folds delivered job reports into automated user context', () {
    final transcript = _journal()
      ..append(
        JobReportEntry(
          id: 'report',
          timestamp: _time,
          responseId: 2,
          reports: const [
            DeliveredJobReport(
              callId: 'call',
              toolName: 'shell',
              succeeded: true,
              body: 'done',
              outstanding: 1,
            ),
          ],
        ),
      );

    final entry = transcript.transcript.entries.single;
    expect(entry.role, Role.user);
    final text = (entry.blocks.single as TranscriptParagraphBlock).text;
    expect(text, contains('<job id="call"'));
    expect(text, contains('<pending>1 job still pending'));
  });

  test('folds delivered agent messages into automated user context', () {
    final transcript = _journal()
      ..append(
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
      );

    final entry = transcript.transcript.entries.single;
    expect(entry.role, Role.user);
    final text = (entry.blocks.single as TranscriptParagraphBlock).text;
    expect(text, contains('<agent_message from="RSRCH"'));
    expect(text, contains('status="stopped"'));
  });

  test('memoizes a system summary checkpoint in the prompt transcript', () {
    final transcript = _journal()
      ..append(
        CompactionEntry(
          id: 'summary',
          timestamp: _time,
          tokensBefore: 10,
          summary: 'remember this',
        ),
      );

    final first = transcript.transcript.entries.single;
    final second = transcript.transcript.entries.single;
    expect(first.role, Role.system);
    expect(first, same(second));
    expect(first.blocks.single.toString(), contains('remember this'));
  });

  group('hasFoldableHistory', () {
    test('is false with nothing committed', () {
      expect(
        _journal().hasFoldableHistory,
        isFalse,
      );
    });

    test('ignores UI-only entries', () {
      final transcript = _journal()
        ..append(NoticeEntry(id: 'notice', timestamp: _time, text: 'welcome'));

      expect(transcript.hasFoldableHistory, isFalse);
    });

    test('is true once a message follows the latest compaction', () {
      final transcript = _journal()
        ..append(_message(Role.user, 'hello'))
        ..append(
          CompactionEntry(
            id: 'fold',
            timestamp: _time,
            summary: 'Said hello.',
            tokensBefore: 10,
          ),
        );
      expect(transcript.hasFoldableHistory, isFalse);

      transcript.append(_message(Role.user, 'more'));
      expect(transcript.hasFoldableHistory, isTrue);
    });
  });

  group('writing', () {
    test('collapses a burst of appends into one save', () async {
      final journal = _journal()
        ..append(_message(Role.user, 'one'))
        ..append(_message(Role.assistant, 'two'))
        ..append(_message(Role.user, 'three'));

      await journal.flush();

      final saved =
          verify(() => _store.save(captureAny())).captured.single
              as AgentSessionData;
      expect(saved.entries, hasLength(3));
    });

    test('never writes an empty history', () async {
      await _journal().flush();

      verifyNever(() => _store.save(any()));
    });

    test('a save behind another carries the newest history', () async {
      final firstWrite = Completer<void>();
      var calls = 0;
      when(() => _store.save(any())).thenAnswer((_) async {
        calls++;
        if (calls == 1) await firstWrite.future;
      });

      final journal = _journal()..append(_message(Role.user, 'one'));
      await pumpEventQueue();
      // The first save is in flight; these two land behind it as one write.
      journal
        ..append(_message(Role.assistant, 'two'))
        ..append(_message(Role.user, 'three'));
      firstWrite.complete();
      await journal.flush();

      final saved = verify(
        () => _store.save(captureAny()),
      ).captured.cast<AgentSessionData>();
      expect(saved, hasLength(2));
      expect(saved.last.entries, hasLength(3));
    });

    test('flush waits for the write in flight', () async {
      final write = Completer<void>();
      var landed = false;
      when(() => _store.save(any())).thenAnswer((_) async {
        await write.future;
        landed = true;
      });

      final journal = _journal()..append(_message(Role.user, 'one'));
      final flushed = journal.flush().then((_) => expect(landed, isTrue));
      write.complete();
      await flushed;
    });

    test('keeps writing after a save fails', () async {
      var calls = 0;
      when(() => _store.save(any())).thenAnswer((_) async {
        if (++calls == 1) throw StateError('disk full');
      });

      final journal = _journal()..append(_message(Role.user, 'one'));
      await journal.flush();

      journal.append(_message(Role.assistant, 'two'));
      await journal.flush();

      expect(calls, 2);
    });
  });
}
