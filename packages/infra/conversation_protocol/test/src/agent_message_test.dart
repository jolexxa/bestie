import 'package:conversation_protocol/conversation_protocol.dart';
import 'package:test/test.dart';

void main() {
  const finished = AgentMessage(
    from: 'call-1',
    title: 'Web Search',
    body: SettledBody(RunFinished(tokens: 42)),
  );

  group('composeAgentMessageText', () {
    test('marks the batch as automated so the model never mistakes it', () {
      expect(composeAgentMessageText([]), agentMessagePreamble);
    });

    test('tags a settle with its sender and how the run ended', () {
      expect(
        composeAgentMessageText([finished]),
        '$agentMessagePreamble\n\n'
        '<agent_message from="call-1" title="Web Search" status="finished">\n'
        'Finished: 42 tokens.\n'
        '</agent_message>',
      );
    });

    test('tags text with its sender and no status', () {
      expect(
        composeAgentMessageText([
          const AgentMessage(
            from: primaryAgentSessionId,
            title: 'Primary',
            body: TextBody('check the tests too'),
          ),
        ]),
        '$agentMessagePreamble\n\n'
        '<agent_message from="primary" title="Primary">\n'
        'check the tests too\n'
        '</agent_message>',
      );
    });

    test('keeps a quote in the title from closing the attribute', () {
      expect(
        composeAgentMessageText([
          const AgentMessage(
            from: 'a',
            title: 'Say "hi"',
            body: TextBody('hi'),
          ),
        ]),
        contains('title="Say &quot;hi&quot;"'),
      );
    });

    test('renders each message of a batch in order', () {
      final text = composeAgentMessageText([
        finished,
        const AgentMessage(from: 'b', title: 'B', body: TextBody('second')),
      ]);

      expect(
        text.indexOf('Finished: 42 tokens.'),
        lessThan(text.indexOf('second')),
      );
    });
  });

  group('outcomes', () {
    test('says how each run ended', () {
      expect(const RunFinished(tokens: 3).status, 'finished');
      expect(const RunFinished(tokens: 3).text, 'Finished: 3 tokens.');
      expect(const RunFinished(tokens: 0).text, 'Finished with no output.');
      expect(const RunFailed(summary: 'boom').status, 'failed');
      expect(const RunFailed(summary: 'boom').text, 'Failed: boom');
      expect(const RunStopped().status, 'stopped');
      expect(const RunStopped().text, 'Stopped.');
    });
  });

  group('AgentMessageEntry', () {
    final entry = AgentMessageEntry(
      id: '0199a0f0-0000-7000-8000-000000000000',
      timestamp: DateTime.utc(2026),
      responseId: 3,
      messages: const [
        finished,
        AgentMessage(
          from: 'call-2',
          title: 'Lint',
          body: SettledBody(RunFailed(summary: 'timed out')),
        ),
        AgentMessage(
          from: 'call-3',
          title: 'Docs',
          body: SettledBody(RunStopped()),
        ),
        AgentMessage(from: 'call-4', title: 'Tests', body: TextBody('done?')),
      ],
    );

    test('survives a round trip through the journal', () {
      final decoded = ConversationEntryMapper.fromJson(entry.toJson());

      expect(decoded, entry);
      expect(entry.toMap()['kind'], 'agent_message');
    });

    test('reads to the model as one user message', () {
      final transcriptEntry = entry.transcriptEntry;

      expect(transcriptEntry.role, Role.user);
      expect(
        (transcriptEntry.blocks.single as TranscriptParagraphBlock).text,
        composeAgentMessageText(entry.messages),
      );
    });
  });
}
