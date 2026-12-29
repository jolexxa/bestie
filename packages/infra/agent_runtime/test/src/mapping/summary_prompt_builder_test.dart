import 'package:agent_runtime/src/mapping/summary_prompt_builder.dart';
import 'package:agent_runtime_protocol/agent_runtime_protocol.dart';
import 'package:test/test.dart';

import '../../helpers.dart';

void main() {
  test('renders the window with reasoning kept only on the last turn', () {
    const builder = SummaryPromptBuilder();
    final prompt = builder.build(
      entries: [
        summaryEntry('Earlier.'),
        userEntry('hi'),
        userEntry('initializing').copyWith(includeInSummary: false),
        assistantEntry(
          reasoning: 'dropped',
          text: 'Calling.',
          toolCalls: const [
            ToolCallDefault(id: 'call_1', name: 'echo', arguments: {}),
          ],
        ),
        toolEntry(
          const ToolCallSucceeded(
            callId: 'call_1',
            toolName: 'echo',
            content: 'ok',
          ),
        ),
        systemNoteEntry('Note.', toolOutput: ' Output.'),
        assistantEntry(reasoning: 'kept ', text: 'Done.'),
        userEntry('ready').copyWith(includeInSummary: false),
      ],
      content: compactionContent,
    );

    expect(
      prompt,
      '<conversation>\n'
      'system: Earlier.\n'
      'user: hi\n'
      'assistant: Calling.<tool_call name="echo" id="call_1" />\n'
      'tool: <tool_response name="echo" call_id="call_1">ok</tool_response>\n'
      'system: Note. Output.\n'
      'assistant: kept Done.\n'
      '</conversation>\n'
      '\n'
      'Use bullets.\n'
      'Begin your reply with "Summary:" and nothing before it.',
    );
  });
}
