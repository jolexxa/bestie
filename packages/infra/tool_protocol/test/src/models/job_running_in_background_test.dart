import 'package:test/test.dart';
import 'package:tool_protocol/tool_protocol.dart';

void main() {
  group('label stamping', () {
    const definition = ToolDefinition(
      name: 'bash',
      description: 'Runs.',
      parameters: {},
      onProgress: r'Running ${command}',
      onSuccess: r'Ran ${command}',
      onError: r'Failed to run ${command}',
      onRunningInBackground: r'Continuing in background: ${command}',
      onJobSuccess: r'Finished: ${command}',
      onJobError: r'Failed: ${command}',
    );

    JobRunningInBackground stamped({ToolDefinition? definition}) =>
        JobRunningInBackground.stamped(
          identity: const ToolCallIdentity(
            conversationId: 'c',
            agentId: 'a',
            responseId: 'r',
            callId: 'call-1',
          ),
          toolName: 'bash',
          arguments: const {'command': 'sleep 30', 'unused': 'noise'},
          definition: definition,
        );

    test('stamps the backgrounded label, not the running one', () {
      // The call has already answered, so reusing its running label reads as
      // if the command had been started a second time.
      final backgrounded = stamped(definition: definition);

      expect(
        backgrounded.labelTemplate,
        r'Continuing in background: ${command}',
      );
      expect(backgrounded.callId, 'call-1');
      expect(backgrounded.toolName, 'bash');
      expect(backgrounded.agentId, 'a');
    });

    test('falls back to the running label for a tool without one', () {
      final backgrounded = stamped(
        definition: const ToolDefinition(
          name: 'bash',
          description: 'Runs.',
          parameters: {},
          onProgress: r'Running ${command}',
          onSuccess: '',
          onError: '',
        ),
      );

      expect(backgrounded.labelTemplate, r'Running ${command}');
    });

    test('keeps only the arguments the label substitutes', () {
      final backgrounded = stamped(definition: definition);

      expect(backgrounded.labelArguments, {'command': 'sleep 30'});
    });

    test('reads its label as plain text', () {
      expect(
        stamped(definition: definition).labelText,
        'Continuing in background: sleep 30',
      );
    });

    test('reads its tool name as the label without a template', () {
      expect(stamped().labelText, 'bash');
    });

    test('leaves the label empty for a tool that declares none', () {
      final backgrounded = stamped(
        definition: const ToolDefinition(
          name: 'bash',
          description: 'Runs.',
          parameters: {},
          onProgress: '',
          onSuccess: '',
          onError: '',
        ),
      );

      expect(backgrounded.labelTemplate, isEmpty);
      expect(backgrounded.labelArguments, isEmpty);
    });

    test('leaves the label empty when the tool is no longer defined', () {
      final backgrounded = stamped();

      expect(backgrounded.labelTemplate, isEmpty);
      expect(backgrounded.labelArguments, isEmpty);
    });
  });
}
