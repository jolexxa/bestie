import 'package:agent_runtime_protocol/agent_runtime_protocol.dart';
import 'package:conversation_protocol/src/conversation_entry.dart';
import 'package:conversation_protocol/src/job_report.dart';
import 'package:test/test.dart';
import 'package:tool_protocol/tool_protocol.dart';

void main() {
  /// A failed job whose outcome is [outcome].
  DeliveredJobReport failing(JobFailed outcome) =>
      DeliveredJobReport.fromJobReport(
        JobReport(
          identity: const ToolCallIdentity(
            conversationId: 'c',
            agentId: 'a',
            responseId: 'r',
            callId: 'call',
          ),
          toolName: 'shell',
          arguments: const {},
          outcome: outcome,
        ),
      );

  test('renders a failed job with its body, not just its message', () {
    // A failure's body is where the tool says how to read what it printed
    // before it fell over, which is most of what its report is worth.
    final report = failing(
      const JobFailed('exit 1', content: 'bash_read(id: "call")'),
    );

    expect(report.body, 'exit 1\n\nbash_read(id: "call")');
    expect(composeJobReportText([report]), isNot(contains('<pending>')));
  });

  test('keeps an unconfirmed release distinct from a failed command', () {
    final report = failing(const JobReleaseUnknown('lost'));
    expect(report.status, DeliveredJobStatus.unknown);
    final transferred = failing(const JobOutcomeUnknown('server holds GPU'));
    expect(transferred.status, DeliveredJobStatus.unknown);
    expect(transferred.resolves(report), isFalse);
  });

  test('renders a failure that left nothing behind as its message alone', () {
    expect(failing(const JobFailed('could not start')).body, 'could not start');
  });

  test('a cancelled job retains its status when a journal is restored', () {
    final entry = JobReportEntry(
      id: '0199d1a0-0000-7000-8000-000000000001',
      timestamp: DateTime.utc(2025),
      responseId: 3,
      reports: [failing(const JobCanceled('stopped', content: 'partial'))],
    );
    final restored =
        ConversationEntryMapper.fromJson(entry.toJson()) as JobReportEntry;
    final report = restored.reports.single;
    expect(report.cancelled, isTrue);
    expect(report.succeeded, isFalse);
    expect(report.body, 'stopped\n\npartial');
    expect(
      composeJobReportText(restored.reports),
      contains('status="cancelled"'),
    );
  });

  test('older reports retain their success and failure meanings', () {
    for (final succeeded in [true, false]) {
      final report = DeliveredJobReportMapper.fromMap({
        'identity': {
          'callId': 'call',
          'agentId': 'agent',
          'responseId': 'r',
          'conversationId': 'conversation',
        },
        'toolName': 'shell',
        'succeeded': succeeded,
        'body': 'cancelled',
      });
      expect(report.succeeded, succeeded);
      expect(report.cancelled, isFalse);
      expect(
        composeJobReportText([report]),
        contains(succeeded ? 'status="success"' : 'status="failure"'),
      );
    }
  });

  test('unknown settlement survives storage without claiming failure', () {
    const pending = DeliveredJobReport(
      identity: ToolCallIdentity(
        conversationId: 'conversation',
        agentId: 'agent',
        responseId: 'r',
        callId: 'call',
      ),
      toolName: 'shell',
      succeeded: false,
      unknown: true,
      body: 'No recorded outcome',
    );
    final restored = DeliveredJobReportMapper.fromJson(pending.toJson());
    expect(restored.status, DeliveredJobStatus.unknown);
    expect(restored.unknown, isTrue);
    expect(restored.succeeded, isFalse);
    expect(restored.cancelled, isFalse);
    expect(composeJobReportText([restored]), contains('status="unknown"'));
    final verified = restored.copyWith(succeeded: true, unknown: false);
    expect(verified.resolves(restored), isTrue);
    expect(verified.resolves(verified), isFalse);
    expect(restored.resolves(restored), isFalse);
    expect(verified.copyWith(toolName: 'other').resolves(restored), isFalse);
    expect(
      verified.copyWith.identity(responseId: 'old').resolves(restored),
      isFalse,
    );
  });

  test('keeps what the job produced for the user, however it ended', () {
    const exit = ExitContribution(status: ExitedWithCode(1));

    expect(
      failing(const JobFailed('exit 1', contribution: exit)).contribution,
      exit,
    );
  });

  group('label stamping', () {
    const definition = ToolDefinition(
      name: 'subagent',
      description: 'Spawns.',
      parameters: {},
      onProgress: r'Starting subagent: ${title}',
      onSuccess: r'Started subagent: ${title}',
      onError: r'Could not start subagent: ${title}',
      onJobSuccess: r'Subagent finished: ${title}',
      onJobError: r'Subagent failed: ${title}',
    );

    JobReport report(JobOutcome outcome) => JobReport(
      identity: const ToolCallIdentity(
        conversationId: 'c',
        agentId: 'a',
        responseId: 'r',
        callId: 'call',
      ),
      toolName: 'subagent',
      arguments: const {
        'title': 'Web Search',
        'prompt': 'a very long prompt',
      },
      outcome: outcome,
    );

    test('stamps the finished-job label and only the arguments it uses', () {
      final delivered = DeliveredJobReport.fromJobReport(
        report(const JobSucceeded('done')),
        definition: definition,
      );

      expect(delivered.labelTemplate, r'Subagent finished: ${title}');
      expect(delivered.labelArguments, {'title': 'Web Search'});
    });

    test('stamps the failed-job label, not the failed-to-start one', () {
      final delivered = DeliveredJobReport.fromJobReport(
        report(const JobFailed('crashed')),
        definition: definition,
      );

      expect(delivered.labelTemplate, r'Subagent failed: ${title}');
    });

    test('leaves the label empty for a tool that declares none', () {
      final delivered = DeliveredJobReport.fromJobReport(
        report(const JobSucceeded('done')),
        definition: const ToolDefinition(
          name: 'subagent',
          description: 'Spawns.',
          parameters: {},
          onProgress: '',
          onSuccess: '',
          onError: '',
        ),
      );

      expect(delivered.labelTemplate, isEmpty);
      expect(delivered.labelArguments, isEmpty);
    });

    test('leaves the label empty when the tool is no longer defined', () {
      final delivered = DeliveredJobReport.fromJobReport(
        report(const JobSucceeded('done')),
      );

      expect(delivered.labelTemplate, isEmpty);
      expect(delivered.labelArguments, isEmpty);
    });
  });

  test('a report entry reaches the model under its own id', () {
    final entry = JobReportEntry(
      id: '0199d1a0-0000-7000-8000-000000000001',
      timestamp: DateTime.utc(2025),
      responseId: 3,
      reports: [failing(const JobFailed('exit 1'))],
    );

    final rendered = entry.transcriptEntry;

    expect(rendered.id.value.uuid, entry.id);
    expect(rendered.role, Role.user);
    expect(rendered.blocks.single.id.value.uuid, entry.id);
    expect(
      (rendered.blocks.single as TranscriptParagraphBlock).text,
      composeJobReportText(entry.reports),
    );
    expect(entry.transcriptEntry, rendered);
  });
}
