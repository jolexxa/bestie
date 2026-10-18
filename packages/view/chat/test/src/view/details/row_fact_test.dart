import 'package:bestie_chat_view/src/view/details/row_fact.dart';
import 'package:conversation_protocol/conversation_protocol.dart';
import 'package:test/test.dart';
import 'package:tool_protocol/tool_protocol.dart';

final _t0 = DateTime.utc(2026);

ToolActivityTimelineItem _tool({
  Contribution? contribution,
  bool running = false,
}) => ToolActivityTimelineItem(
  id: 't1',
  timestamp: _t0,
  stat: BlockStat(startedAt: _t0, endedAt: _t0),
  toolCall: const ToolCallDefault(id: 'tc1', name: 'bash', arguments: {}),
  running: running,
  result: running
      ? null
      : ToolCallSucceeded(
          callId: 'tc1',
          toolName: 'bash',
          content: '',
          contribution: contribution,
        ),
);

void main() {
  group('RowFact.fromTimelineItem', () {
    RowFact? factOf(Contribution? contribution) => RowFact.fromTimelineItem(
      _tool(contribution: contribution),
      stoppable: true,
    );

    test('says nothing for a clean exit', () {
      expect(
        factOf(const ExitContribution(status: ExitedWithCode(0))),
        isNull,
      );
    });

    test('names an exit that was not clean', () {
      for (final status in const [
        ExitedWithCode(3),
        KilledBySignal(9),
        ExitUnreported(),
      ]) {
        final fact = factOf(ExitContribution(status: status));
        expect(fact, isA<ExitFact>().having((f) => f.status, 'status', status));
      }
    });

    test('counts the lines an edit put in and took out', () {
      final fact = factOf(
        const DiffContribution(
          path: 'a.dart',
          lines: 10,
          chars: 100,
          added: 2,
          removed: 1,
        ),
      );
      expect((fact! as ChangeFact).text, '+2 −1');
    });

    test('counts the lines of a new file', () {
      final fact = factOf(
        const CreatedFileContribution(path: 'a.dart', lines: 12, chars: 100),
      );
      expect((fact! as ChangeFact).text, '+12');
    });

    test('says nothing for a call that left nothing to count', () {
      expect(factOf(null), isNull);
    });

    test('offers to stop a running row only while Esc stops the turn', () {
      expect(
        RowFact.fromTimelineItem(_tool(running: true), stoppable: true),
        isA<StopHint>(),
      );
      expect(
        RowFact.fromTimelineItem(_tool(running: true), stoppable: false),
        isNull,
      );
    });

    test('offers to stop a call still being written', () {
      expect(
        RowFact.fromTimelineItem(
          ToolCallDraftTimelineItem(id: 'd1', timestamp: _t0),
          stoppable: true,
        ),
        isA<StopHint>(),
      );
    });

    test('reads a settled job and its report', () {
      const report = DeliveredJobReport(
        callId: 'tc1',
        toolName: 'bash',
        succeeded: false,
        body: '',
        outstanding: 0,
        contribution: ExitContribution(status: ExitedWithCode(1)),
      );
      const job = JobRunningInBackground(
        conversationId: 'conversation',
        agentId: 'agent',
        callId: 'tc1',
        toolName: 'bash',
      );
      expect(
        RowFact.fromTimelineItem(
          BackgroundJobTimelineItem(
            id: 'j1',
            timestamp: _t0,
            job: job,
            settled: report,
          ),
          stoppable: false,
        ),
        isA<ExitFact>(),
      );
      expect(
        RowFact.fromTimelineItem(
          JobReportTimelineItem(id: 'r1', timestamp: _t0, report: report),
          stoppable: false,
        ),
        isA<ExitFact>(),
      );
    });
  });

  group('ExitStatusText', () {
    test('reads as the shell would say it', () {
      expect(const ExitedWithCode(3).text, 'exit 3');
      expect(const KilledBySignal(9).text, 'signal 9');
      expect(const ExitUnreported().text, 'exit ?');
    });
  });
}
