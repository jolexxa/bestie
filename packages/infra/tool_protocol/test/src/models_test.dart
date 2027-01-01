import 'package:test/test.dart';
import 'package:tool_protocol/tool_protocol.dart';

const _hunk = DiffHunk(
  oldStart: 10,
  oldCount: 3,
  newStart: 10,
  newCount: 3,
  lines: [
    DiffLine(kind: DiffLineKind.context, text: 'before'),
    DiffLine(kind: DiffLineKind.removed, text: 'old line'),
    DiffLine(kind: DiffLineKind.added, text: 'new line'),
    DiffLine(kind: DiffLineKind.context, text: 'after'),
  ],
);

void main() {
  test('a failed write keeps the report until acknowledged', () {
    expect(const JobRecorded().complete, isTrue);
    expect(const JobDisplaced().complete, isTrue);
    expect(const JobSaveFailed().complete, isFalse);
  });

  test('binary command recordings are distinct from text records', () {
    const identity = ToolCallIdentity(
      conversationId: 'c',
      agentId: 'a',
      responseId: 'r',
      callId: 'job',
    );
    ToolOutputKind kind(String tool) => ToolOutput(
      identity: identity,
      toolName: tool,
      evidenceId: 'receipt',
      readableBytes: 12,
    ).kind;
    expect(kind('bash'), ToolOutputKind.shell);
    expect(kind('bash_read'), ToolOutputKind.text);
    expect(kind('search'), ToolOutputKind.text);
  });

  group('ToolCallsAbandoned', () {
    test('names the calls an agent gave up', () {
      const identity = ToolCallIdentity(
        conversationId: 'conversation-1',
        agentId: 'agent-1',
        responseId: 'r',
        callId: 'call-1',
      );
      final calls = {identity};
      final abandoned = ToolCallsAbandoned(calls: calls);
      calls.clear();
      expect(abandoned.calls, {identity});
      expect(abandoned.calls.clear, throwsUnsupportedError);
    });
  });

  group('FileDiff', () {
    test('writes every hunk out as unified diff text', () {
      const diff = FileDiff(hunks: [_hunk, _hunk], added: 2, removed: 2);

      expect(
        diff.unified('lib/a.dart'),
        [
          '--- a/lib/a.dart',
          '+++ b/lib/a.dart',
          '@@ -10,3 +10,3 @@',
          ' before',
          '-old line',
          '+new line',
          ' after',
          '@@ -10,3 +10,3 @@',
          ' before',
          '-old line',
          '+new line',
          ' after',
        ].join('\n'),
      );
    });

    test('a change with no hunks is only its headers', () {
      const diff = FileDiff(hunks: [], added: 0, removed: 0);

      expect(diff.unified('a.txt'), '--- a/a.txt\n+++ b/a.txt');
    });
  });

  group('Contribution', () {
    test('a stored body credits its sources in order', () {
      const stored = StoredOutputContribution(
        summary: '2 topics',
        lines: 4,
        chars: 40,
        sources: [
          Source(url: 'https://a.test', title: 'A'),
          Source(url: 'https://b.test'),
        ],
      );

      final restored = ContributionMapper.fromMap(stored.toMap());

      expect(restored, stored);
      expect(stored.type, 'stored');
      expect(stored.sources.map((source) => source.title), ['A', null]);
    });

    test('a stored body credits nothing unless told otherwise', () {
      const stored = StoredOutputContribution(
        summary: 'a page',
        lines: 1,
        chars: 1,
      );

      expect(ContributionMapper.fromMap(stored.toMap()), stored);
      expect(stored.sources, isEmpty);
    });

    test('round-trips a diff through json under its own type', () {
      const contribution = DiffContribution(
        path: 'lib/main.dart',
        lines: 5,
        chars: 48,
        added: 1,
        removed: 1,
      );

      final json = contribution.toMap();
      final restored = ContributionMapper.fromMap(json);

      expect(json['type'], 'diff');
      expect(restored, isA<DiffContribution>());
      expect(restored.type, 'diff');
      expect(restored, contribution);
    });

    test('round-trips a created file through json under its own type', () {
      const contribution = CreatedFileContribution(
        path: 'lib/new.dart',
        lines: 1,
        chars: 15,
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

  group('JobRunningInBackground', () {
    test('carries the call it came from and reads as its row does', () {
      const job = JobRunningInBackground(
        identity: ToolCallIdentity(
          conversationId: 'conversation',
          agentId: 'agent',
          responseId: 'r',
          callId: 'call-1',
        ),
        toolName: 'bash',
        labelTemplate: r'Running ${command}',
        labelArguments: {'command': 'sleep 30'},
      );

      expect(job.conversationId, 'conversation');
      expect(job.agentId, 'agent');
      expect(job.callId, 'call-1');
      expect(job.toolName, 'bash');
      expect(job.labelTemplate, r'Running ${command}');
      expect(job.labelArguments, {'command': 'sleep 30'});
      expect(JobRunningInBackgroundMapper.fromJson(job.toJson()), job);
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
    test('retains a contribution on a successful outcome', () async {
      const contribution = CreatedFileContribution(
        path: 'a.txt',
        lines: 1,
        chars: 2,
      );
      final outcome = await Job.done(
        'done',
        contribution: contribution,
      ).settled;

      expect((outcome as JobSucceeded).contribution, contribution);
    });

    test('retains partial output on a failed outcome', () async {
      final outcome = await Job.failed('failed', content: 'partial').settled;

      expect((outcome as JobFailed).content, 'partial');
    });

    test('retains a contribution on a failed outcome', () async {
      const exit = ExitContribution(status: ExitedWithCode(1));
      final outcome = await Job.failed('failed', contribution: exit).settled;

      expect(outcome.contribution, exit);
    });

    test('a canceled outcome keeps what the work produced', () {
      const exit = ExitContribution(status: KilledBySignal(15));

      expect(
        const JobCanceled('stopped', contribution: exit).contribution,
        exit,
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
        contribution: exit,
      );

      final restored = ToolCallResponseMapper.fromMap(response.toMap());

      expect(restored.contribution, exit);
      expect(restored.modelText, isNot(contains('exit')));
    });

    test('a canceled call produced nothing for the user', () {
      const response = ToolCallCanceled(
        callId: 'call',
        toolName: 'shell',
        message: 'stopped',
      );

      expect(response.contribution, isNull);
    });
  });

  group('JobReport', () {
    const report = JobReport(
      identity: ToolCallIdentity(
        conversationId: 'conversation',
        agentId: 'agent',
        responseId: 'r',
        callId: 'call-1',
      ),
      toolName: 'bash',
      arguments: {'command': 'ls'},
      outcome: JobSucceeded('done'),
    );

    test('addresses the agent that started its call', () {
      expect(report.conversationId, 'conversation');
      expect(report.agentId, 'agent');
      expect(report.callId, 'call-1');
      expect(report.toolName, 'bash');
      expect(report.arguments, {'command': 'ls'});
    });
  });

  group('ToolCallInvocation', () {
    ToolCallInvocation invocationWith({
      required int maxOutputChars,
      Map<String, Object?> arguments = const {'command': 'ls'},
    }) => ToolCallInvocation(
      identity: const ToolCallIdentity(
        conversationId: 'conversation',
        agentId: 'agent',
        responseId: 'r',
        callId: 'call-1',
      ),
      toolName: 'bash',
      outputPath: 'out/call-1',
      maxOutputChars: maxOutputChars,
      arguments: arguments,
    );

    test('snapshots nested input before dispatch', () {
      final inputs = [
        <String, Object?>{'path': 'before'},
      ];
      final call = invocationWith(
        maxOutputChars: 640,
        arguments: {'inputs': inputs},
      );
      inputs.single['path'] = 'after';
      final items = call.arguments['inputs']! as List<Object?>;
      final item = items.single! as Map<String, Object?>;
      expect(item['path'], 'before');
      expect(item.clear, throwsUnsupportedError);
      expect(items.clear, throwsUnsupportedError);
      expect(
        () => invocationWith(
          maxOutputChars: 640,
          arguments: {'hidden': Object()},
        ),
        throwsArgumentError,
      );
    });

    test('carries the call, where it may write, and its allowance', () {
      final invocation = invocationWith(maxOutputChars: 640);

      expect(invocation.conversationId, 'conversation');
      expect(invocation.agentId, 'agent');
      expect(invocation.callId, 'call-1');
      expect(invocation.toolName, 'bash');
      expect(invocation.outputPath, 'out/call-1');
      expect(invocation.maxOutputChars, 640);
      final resolved = invocation.withPath('/work/file');
      expect(resolved.arguments, {'command': 'ls', 'path': '/work/file'});
      expect(resolved.agentId, invocation.agentId);
      expect(resolved.callId, invocation.callId);
      expect(resolved.conversationId, invocation.conversationId);
      expect(resolved.outputPath, invocation.outputPath);
      expect(resolved.maxOutputChars, invocation.maxOutputChars);
      expect(resolved.toolName, invocation.toolName);
      expect(invocation.arguments, {'command': 'ls'});
    });
  });
}
