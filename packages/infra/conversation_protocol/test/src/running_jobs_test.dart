import 'package:conversation_protocol/conversation_protocol.dart';
import 'package:test/test.dart';
import 'package:tool_protocol/tool_protocol.dart';

final _time = DateTime.utc(2025);

JobRunningInBackgroundEntry _running(String callId) =>
    JobRunningInBackgroundEntry(
      id: 'bg-$callId',
      timestamp: _time,
      job: JobRunningInBackground(
        identity: ToolCallIdentity(
          conversationId: 'conversation',
          agentId: 'agent',
          responseId: 'r',
          callId: callId,
        ),
        toolName: 'bash',
      ),
    );

DeliveredJobReport _report(String callId) => DeliveredJobReport(
  identity: ToolCallIdentity(
    conversationId: 'conversation',
    agentId: 'agent',
    responseId: 'r',
    callId: callId,
  ),
  toolName: 'bash',
  succeeded: true,
  body: 'done',
);

JobReportEntry _reporting(List<String> callIds) => JobReportEntry(
  id: 'reports-${callIds.join('-')}',
  timestamp: _time,
  responseId: 2,
  reports: [for (final callId in callIds) _report(callId)],
);

void main() {
  group('RunningJobs', () {
    test('keys every delivered report by its call', () {
      final entries = [
        _running('a'),
        _reporting(['a', 'b']),
        _reporting(['c']),
      ];

      expect(entries.reportsByCall.keys.map((identity) => identity.callId), [
        'a',
        'b',
        'c',
      ]);
      expect(entries.reportsByCall[_report('b').identity]?.callId, 'b');
    });

    test('lists the jobs noted as running that have not reported, in '
        'order', () {
      // The report may come after the job in the entry list, so pairing
      // needs the whole list read first.
      final entries = [
        _running('first'),
        _running('reported'),
        _reporting(['reported']),
        _running('last'),
      ];

      expect(entries.runningJobs.map((job) => job.callId), ['first', 'last']);
    });

    test('is empty without jobs', () {
      expect(
        <ConversationEntry>[
          _reporting(['a']),
        ].runningJobs,
        isEmpty,
      );
    });
  });
}
