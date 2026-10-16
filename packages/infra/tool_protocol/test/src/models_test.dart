import 'package:test/test.dart';
import 'package:tool_protocol/tool_protocol.dart';

void main() {
  group('Contribution', () {
    test('carries a source url and optional title', () {
      const contribution = SourceContribution(
        url: 'https://example.test',
        title: 'Example',
      );

      expect(contribution.url, 'https://example.test');
      expect(contribution.title, 'Example');
      expect(contribution.type, 'source');
    });

    test('round-trips a diff through json under its own type', () {
      const contribution = DiffContribution(
        path: 'lib/main.dart',
        diff: FileDiff(
          hunks: [
            DiffHunk(
              oldStart: 1,
              oldCount: 2,
              newStart: 1,
              newCount: 2,
              lines: [
                DiffLine(kind: DiffLineKind.context, text: 'a'),
                DiffLine(kind: DiffLineKind.removed, text: 'b'),
                DiffLine(kind: DiffLineKind.added, text: 'c'),
              ],
            ),
          ],
          added: 1,
          removed: 1,
        ),
      );

      final json = contribution.toMap();
      final restored = ContributionMapper.fromMap(json);

      expect(json['type'], 'diff');
      expect(restored, isA<DiffContribution>());
      expect(restored.type, 'diff');
      expect(restored, contribution);
      expect((restored as DiffContribution).diff.truncated, isFalse);
    });

    test('round-trips a created file through json under its own type', () {
      const contribution = CreatedFileContribution(
        path: 'lib/new.dart',
        text: 'void main() {}\n',
        lines: 1,
        truncated: true,
      );

      final json = contribution.toMap();
      final restored = ContributionMapper.fromMap(json);

      expect(json['type'], 'created');
      expect(restored, isA<CreatedFileContribution>());
      expect(restored.type, 'created');
      expect(restored, contribution);
    });

    test('round-trips a stored output through json under its own type', () {
      const contribution = StoredOutputContribution(
        summary: '3 results',
        lines: 40,
        chars: 2048,
      );

      final json = contribution.toMap();
      final restored = ContributionMapper.fromMap(json);

      expect(json['type'], 'stored');
      expect(restored, isA<StoredOutputContribution>());
      expect(restored.type, 'stored');
      expect(restored, isA<RecordContribution>());
      expect(restored, contribution);
    });

    for (final status in const <ExitStatus>[
      ExitedWithCode(3),
      KilledBySignal(9),
      ExitUnreported(),
    ]) {
      test('round-trips a $status exit through json under its own type', () {
        final contribution = ExitContribution(status: status);

        final json = contribution.toMap();
        final restored = ContributionMapper.fromMap(json);

        expect(json['type'], 'exit');
        expect(restored, isA<ExitContribution>());
        expect(restored.type, 'exit');
        expect(restored, contribution);
      });
    }
  });

  group('JobBackgrounded', () {
    test('carries the call it came from, arguments and all', () {
      const job = JobBackgrounded(
        conversationId: 'conversation',
        agentId: 'agent',
        callId: 'call-1',
        toolName: 'bash',
        arguments: {'command': 'sleep 30'},
      );

      expect(job.conversationId, 'conversation');
      expect(job.agentId, 'agent');
      expect(job.callId, 'call-1');
      expect(job.toolName, 'bash');
      expect(job.arguments, {'command': 'sleep 30'});
    });
  });

  group('ToolCall', () {
    test('distinguishes default from reasoning calls', () {
      const normal = ToolCallDefault(id: 'call', name: 'search', arguments: {});
      const reasoning = ToolCallReasoning(
        id: 'call',
        name: 'search',
        arguments: {},
      );

      expect(normal, isA<ToolCallDefault>());
      expect(reasoning, isA<ToolCallReasoning>());
    });
  });

  group('Job', () {
    test('retains contributions on a successful outcome', () async {
      const contribution = SourceContribution(url: 'https://example.test');
      final outcome = await Job.done(
        'done',
        contributions: [contribution],
      ).settled;

      expect((outcome as JobSucceeded).contributions, [contribution]);
    });

    test('retains partial output on a failed outcome', () async {
      final outcome = await Job.failed('failed', content: 'partial').settled;

      expect((outcome as JobFailed).content, 'partial');
    });

    test('retains contributions on a failed outcome', () async {
      const exit = ExitContribution(status: ExitedWithCode(1));
      final outcome = await Job.failed(
        'failed',
        contributions: [exit],
      ).settled;

      expect(outcome.contributions, [exit]);
    });

    test('a canceled outcome keeps what the work produced', () {
      const exit = ExitContribution(status: KilledBySignal(15));

      expect(
        const JobCanceled('stopped', contributions: [exit]).contributions,
        [exit],
      );
    });
  });

  group('ToolCallResponse', () {
    test('carries identity independently from its terminal payload', () {
      const response = ToolCallInBackground(
        callId: 'call',
        toolName: 'shell',
        content: 'working',
      );

      expect(response.callId, 'call');
      expect(response.toolName, 'shell');
      expect(response.modelText, 'working');
    });

    test('a failure keeps what the call produced for the user', () {
      const exit = ExitContribution(status: ExitedWithCode(2));
      const response = ToolCallFailed(
        callId: 'call',
        toolName: 'shell',
        message: 'Exited with code 2.',
        contributions: [exit],
      );

      final restored = ToolCallResponseMapper.fromMap(response.toMap());

      expect(restored.contributions, [exit]);
      expect(restored.modelText, isNot(contains('exit')));
    });

    test('a canceled call produced nothing for the user', () {
      const response = ToolCallCanceled(
        callId: 'call',
        toolName: 'shell',
        message: 'stopped',
      );

      expect(response.contributions, isEmpty);
    });
  });

  group('JobReport', () {
    JobReport reportWith({required int outstanding}) => JobReport(
      conversationId: 'conversation',
      agentId: 'agent',
      callId: 'call-1',
      toolName: 'bash',
      arguments: const {'command': 'ls'},
      outcome: const JobSucceeded('done'),
      outstanding: outstanding,
    );

    test('addresses the agent that started its call', () {
      final report = reportWith(outstanding: 2);

      expect(report.conversationId, 'conversation');
      expect(report.agentId, 'agent');
      expect(report.callId, 'call-1');
      expect(report.toolName, 'bash');
      expect(report.arguments, {'command': 'ls'});
      expect(report.outstanding, 2);
    });
  });

  group('ToolCallInvocation', () {
    ToolCallInvocation invocationWith({required int maxOutputChars}) =>
        ToolCallInvocation(
          conversationId: 'conversation',
          agentId: 'agent',
          callId: 'call-1',
          toolName: 'bash',
          outputPath: 'out/call-1',
          maxOutputChars: maxOutputChars,
          arguments: const {'command': 'ls'},
        );

    test('carries the call, where it may write, and its allowance', () {
      final invocation = invocationWith(maxOutputChars: 640);

      expect(invocation.conversationId, 'conversation');
      expect(invocation.agentId, 'agent');
      expect(invocation.callId, 'call-1');
      expect(invocation.toolName, 'bash');
      expect(invocation.outputPath, 'out/call-1');
      expect(invocation.maxOutputChars, 640);
      expect(invocation.arguments, {'command': 'ls'});
    });
  });
}
