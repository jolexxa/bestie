import 'package:bestie/src/app/prompts/compaction_prompt_content_builder.dart';
import 'package:test/test.dart';
import 'package:tool_protocol/tool_protocol.dart';

void main() {
  const builder = BestieCompactionPromptContentBuilder();

  JobRunningInBackground job(String callId, {String template = ''}) =>
      JobRunningInBackground(
        conversationId: 'conversation',
        agentId: 'agent',
        callId: callId,
        toolName: 'shell',
        labelTemplate: template,
        labelArguments: const {'command': 'dart test'},
      );

  test('asks for a structured summary, beginning at its first header', () {
    final content = builder.build(runningJobs: const []);

    expect(content.instruction, contains('output ONLY the structured summary'));
    expect(content.prefill, '## Goal\n');
    expect(content.format, contains('## Critical Context\n'));
    expect(content.format, isNot(contains('## Background jobs')));
  });

  test('lists the jobs still running, by call id, before the format', () {
    final content = builder.build(
      runningJobs: [
        job('call-1', template: r'running ${command}'),
        job('call-2'),
      ],
    );

    expect(
      content.format,
      contains(
        '## Background jobs\n'
        'These are still running. Carry each one into Critical Context by '
        'call id and note the reason it was started so that the next '
        'assistant can recognize the result when it lands.\n'
        '- call-1 — shell: running dart test\n'
        '- call-2 — shell: shell\n'
        '\n'
        'Use this format:\n',
      ),
    );
  });
}
