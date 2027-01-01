import 'package:bestie_chat_view/src/view/components/tool_label.dart';
import 'package:conversation_protocol/conversation_protocol.dart';
import 'package:test/test.dart';
import 'package:tool_protocol/tool_protocol.dart'
    show JobRunningInBackground, ToolCallDefault;

void main() {
  group('interpolateLabel', () {
    test('splits literals and interpolated values into styled spans', () {
      expect(
        interpolateLabel(r'Read ${path:basename}', {'path': '/a/notes.txt'}),
        const [
          LabelSpan('Read ', SpanRole.literal),
          LabelSpan('notes.txt', SpanRole.value),
        ],
      );
    });

    test('applies each modifier', () {
      expect(
        interpolateLabel(r'${q:quoted}', {'q': 'poodles'}).single,
        const LabelSpan('"poodles"', SpanRole.value),
      );
      expect(
        interpolateLabel(r'${u:host}', {'u': 'https://example.com/x'}).single,
        const LabelSpan('example.com', SpanRole.value),
      );
      expect(
        interpolateLabel(r'${s:lower}', {'s': 'LOUD'}).single,
        const LabelSpan('loud', SpanRole.value),
      );
    });

    test('falls back to the raw value when a modifier cannot apply', () {
      expect(
        interpolateLabel(r'${p:basename}', {'p': 'bare'}).single.text,
        'bare',
      );
      expect(
        interpolateLabel(r'${u:host}', {'u': 'not a url'}).single.text,
        'not a url',
      );
    });

    test('drops a missing argument and trims surrounding space', () {
      expect(interpolateLabel(r'Listing files ${path}', const {}), const [
        LabelSpan('Listing files', SpanRole.literal),
      ]);
    });

    test('stringifies non-string argument values', () {
      expect(
        interpolateLabel(r'= ${n}', {'n': 42}).last,
        const LabelSpan('42', SpanRole.value),
      );
    });

    // A stub row is one line. A heredoc or a multi-line script laid out
    // verbatim pushes the rest of the conversation off the screen.
    test('flattens a multi-line argument onto one line', () {
      expect(
        interpolateLabel(r'Ran ${command}', {
          'command': 'for i in 1 2; do\r\n  echo one\ndone\n',
        }).last,
        const LabelSpan('for i in 1 2; do echo one done', SpanRole.value),
      );
    });

    // Flattening happens first, so `truncate` counts what will be drawn
    // rather than the breaks and indentation that are about to be dropped.
    test('flattens before truncating', () {
      final span = interpolateLabel(r'${c:truncate}', {
        'c': 'a\n${'b' * 200}',
      }).single;

      expect(span.text, startsWith('a bbb'));
      expect(span.text, endsWith('…'));
    });
  });

  group('ToolActivityLabel', () {
    ToolActivityTimelineItem item({String? template}) =>
        ToolActivityTimelineItem(
          id: 't1',
          timestamp: DateTime.utc(2026),
          stat: BlockStat(
            startedAt: DateTime.utc(2026),
            endedAt: DateTime.utc(2026),
          ),
          toolCall: const ToolCallDefault(
            id: 'tc1',
            name: 'calculator',
            arguments: {'expression': '2+2'},
          ),
          labelTemplate: template,
        );

    test('interpolates its template against the call arguments', () {
      expect(item(template: r'Calculated ${expression}').labelSpans, const [
        LabelSpan('Calculated ', SpanRole.literal),
        LabelSpan('2+2', SpanRole.value),
      ]);
    });

    test('falls back to the tool name without a template', () {
      expect(item().labelSpans, const [
        LabelSpan('calculator', SpanRole.literal),
      ]);
    });
  });

  group('StubLabel', () {
    final when = DateTime.utc(2026);
    const job = JobRunningInBackground(
      identity: ToolCallIdentity(
        conversationId: 'conversation',
        agentId: 'agent',
        responseId: 'r',
        callId: 'tc1',
      ),
      toolName: 'bash',
      labelTemplate: r'Running ${command}',
      labelArguments: {'command': 'sleep 30'},
    );
    const report = DeliveredJobReport(
      identity: ToolCallIdentity(
        conversationId: 'conversation',
        agentId: 'agent',
        responseId: 'r',
        callId: 'tc1',
      ),
      toolName: 'bash',
      succeeded: true,
      body: 'done',
      labelTemplate: r'Ran ${command}',
      labelArguments: {'command': 'sleep 30'},
    );

    test('reads a tool call, its job, and its report', () {
      final call = ToolActivityTimelineItem(
        id: 't1',
        timestamp: when,
        stat: BlockStat(startedAt: when, endedAt: when),
        toolCall: const ToolCallDefault(
          id: 'tc1',
          name: 'bash',
          arguments: {'command': 'ls'},
        ),
        labelTemplate: r'Ran ${command}',
      );
      final running = BackgroundJobTimelineItem(
        id: 'j1',
        timestamp: when,
        job: job,
      );
      final settled = JobReportTimelineItem(
        id: 's1',
        timestamp: when,
        report: report,
      );

      expect(call.stubLabel, call.labelSpans);
      expect(running.stubLabel, job.labelSpans);
      expect(settled.stubLabel, report.labelSpans);
    });

    test('reads an agent message without its sender, whom the speaker label '
        'names', () {
      const message = AgentMessage(
        from: 'call-1',
        name: AgentName('RSRCH'),
        body: TextBody('hi'),
      );
      final row = AgentMessageTimelineItem(
        id: 'am1',
        timestamp: when,
        message: message,
      );

      expect(row.stubLabel, message.spokenLabelSpans);
    });

    test('is null for a row without one', () {
      final message = MessageTimelineItem(
        id: 'm1',
        role: Role.user,
        timestamp: when,
        blocks: const [],
      );
      expect(message.stubLabel, isNull);
    });
  });

  group('JobReportLabel', () {
    test('interpolates the label stamped at delivery', () {
      const report = DeliveredJobReport(
        identity: ToolCallIdentity(
          conversationId: 'conversation',
          agentId: 'agent',
          responseId: 'r',
          callId: 'call-1',
        ),
        toolName: 'subagent',
        succeeded: true,
        body: 'done',
        labelTemplate: r'Subagent finished: ${title}',
        labelArguments: {'title': 'Research'},
      );

      expect(report.labelSpans, const [
        LabelSpan('Subagent finished: ', SpanRole.literal),
        LabelSpan('Research', SpanRole.value),
      ]);
    });

    test('falls back to the tool name without a stamped label', () {
      const report = DeliveredJobReport(
        identity: ToolCallIdentity(
          conversationId: 'conversation',
          agentId: 'agent',
          responseId: 'r',
          callId: 'call-1',
        ),
        toolName: 'shell',
        succeeded: true,
        body: 'done',
      );

      expect(report.labelSpans, const [LabelSpan('shell', SpanRole.literal)]);
    });
  });

  group('AgentMessageLabel', () {
    List<LabelSpan> labelOf(MessageBody body) => AgentMessage(
      from: 'call-1',
      name: const AgentName('RSRCH'),
      body: body,
    ).labelSpans;

    test('leads with what the message is, then who sent it', () {
      expect(labelOf(const TextBody('hi')), const [
        LabelSpan('Message from ', SpanRole.literal),
        LabelSpan('RSRCH', SpanRole.value),
      ]);
    });

    test("says how the sender's run ended", () {
      expect(
        labelOf(const SettledBody(RunFinished(tokens: 1))).first.text,
        'Agent finished: ',
      );
      expect(
        labelOf(const SettledBody(RunFailed(summary: 'boom'))).first.text,
        'Agent failed: ',
      );
      expect(
        labelOf(const SettledBody(RunStopped())).first.text,
        'Agent stopped: ',
      );
    });

    test('says only what the message says, or how the run ended, where its '
        'sender is named beside it', () {
      List<String> spoken(MessageBody body) => AgentMessage(
        from: 'call-1',
        name: const AgentName('RSRCH'),
        body: body,
      ).spokenLabelSpans.map((span) => span.text).toList();

      expect(spoken(const TextBody('  check the tests\nthen lint')), [
        'check the tests',
      ]);
      expect(spoken(const SettledBody(RunFinished(tokens: 1))), ['Finished']);
      expect(spoken(const SettledBody(RunFailed(summary: 'boom'))), ['Failed']);
      expect(spoken(const SettledBody(RunStopped())), ['Stopped']);
    });
  });
}
