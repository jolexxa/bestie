import 'package:engine_templates/engine_templates.dart';
import 'package:test/test.dart';
import 'package:tool_protocol/tool_protocol.dart';

void main() {
  group('Qwen4ExpPromptFormatter', () {
    const formatter = Qwen4ExpPromptFormatter();

    String format({
      List<PromptMessage> messages = const [PromptUserMessage('Hello.')],
      String mode = 'high',
      String? prefill,
    }) => formatter.format(
      messages: messages,
      tools: const [],
      reasoningMode: mode,
      assistantPrefill: prefill,
    );

    test('writes each supported effort and defaults to high', () {
      for (final effort in ['low', 'high', 'xhigh']) {
        expect(
          format(mode: effort),
          startsWith(
            '<|im_start|>system\nReasoning effort is set to $effort.',
          ),
        );
      }
      expect(
        format(mode: 'auto'),
        contains('Reasoning effort is set to high.'),
      );
      expect(
        format(mode: 'medium'),
        contains('Reasoning effort is set to high.'),
      );
    });

    test('opens thinking for efforts and closes it when off', () {
      expect(format(), endsWith('<|im_start|>assistant\n<think>'));
      expect(
        format(mode: 'off'),
        endsWith('<|im_start|>assistant\n<think></think>'),
      );
      expect(format(mode: 'off'), contains('Reasoning effort is set to off.'));
    });

    test('reports only effort modes as reasoning-prefilled', () {
      for (final effort in ['low', 'high', 'xhigh']) {
        expect(formatter.prefillsReasoning(effort), isTrue);
      }
      expect(formatter.prefillsReasoning('off'), isFalse);
    });

    test('appends the assistant prefill after the think prologue', () {
      expect(
        format(prefill: 'Continue.'),
        endsWith('<|im_start|>assistant\n<think>Continue.'),
      );
      expect(
        format(mode: 'off', prefill: 'Answer.'),
        endsWith('<|im_start|>assistant\n<think></think>Answer.'),
      );
    });

    test('renders developer as system without trimming user content', () {
      final prompt = format(
        messages: const [
          PromptDeveloperMessage('Follow the rules.'),
          PromptUserMessage('  Keep my spacing.  '),
        ],
      );

      expect(
        prompt,
        contains('<|im_start|>system\nFollow the rules.<|im_end|>\n'),
      );
      expect(
        prompt,
        contains('<|im_start|>user\n  Keep my spacing.  <|im_end|>\n'),
      );
    });

    test('preserves reasoning on every historical assistant turn', () {
      final prompt = format(
        messages: const [
          PromptAssistantMessage(content: 'First.', reasoning: ' Old plan. '),
          PromptUserMessage('Next.'),
          PromptAssistantMessage(
            content: ' Second. ',
            reasoning: ' New plan. ',
          ),
        ],
      );

      expect(
        prompt,
        contains('<|im_start|>assistant\n<think>Old plan.</think>First.'),
      );
      expect(
        prompt,
        contains('<|im_start|>assistant\n<think>New plan.</think>Second.'),
      );
    });

    test('writes each tool result as a separate tool turn', () {
      final prompt = format(
        messages: const [
          PromptToolMessage(toolCallId: '1', name: 'search', content: 'One'),
          PromptToolMessage(toolCallId: '2', name: 'search', content: 'Two'),
        ],
      );

      expect(
        prompt,
        contains(
          '<|im_start|>tool\nOne\n<|im_end|>\n'
          '<|im_start|>tool\nTwo\n<|im_end|>\n',
        ),
      );
      expect(prompt, isNot(contains('<tool_response>')));
    });

    test('sorts a resolved tool-result run by assistant call order', () {
      final prompt = format(
        messages: const [
          PromptAssistantMessage(
            toolCalls: [
              ToolCallDefault(id: 'first', name: 'a', arguments: {}),
              ToolCallDefault(id: 'second', name: 'b', arguments: {}),
            ],
          ),
          PromptToolMessage(toolCallId: 'second', name: 'b', content: 'B'),
          PromptToolMessage(toolCallId: 'first', name: 'a', content: 'A'),
        ],
      );

      expect(
        prompt.indexOf('<|im_start|>tool\nA\n'),
        lessThan(prompt.indexOf('<|im_start|>tool\nB\n')),
      );
    });

    test(
      'orders results stably using the last assistant across system turns',
      () {
        final prompt = format(
          messages: const [
            PromptAssistantMessage(
              toolCalls: [
                ToolCallDefault(id: 'first', name: 'a', arguments: {}),
                ToolCallDefault(id: 'second', name: 'b', arguments: {}),
              ],
            ),
            PromptSystemMessage('Update'),
            PromptToolMessage(toolCallId: 'second', name: 'b', content: 'B'),
            PromptToolMessage(toolCallId: 'first', name: 'a', content: 'A1'),
            PromptToolMessage(toolCallId: 'first', name: 'a', content: 'A2'),
          ],
        );
        expect(
          prompt,
          contains(
            '<|im_start|>tool\nA1\n<|im_end|>\n'
            '<|im_start|>tool\nA2\n<|im_end|>\n'
            '<|im_start|>tool\nB\n<|im_end|>\n',
          ),
        );
      },
    );

    test('keeps input order when any tool result ID is unresolved', () {
      final prompt = format(
        messages: const [
          PromptAssistantMessage(
            toolCalls: [
              ToolCallDefault(id: 'first', name: 'a', arguments: {}),
              ToolCallDefault(id: 'second', name: 'b', arguments: {}),
            ],
          ),
          PromptToolMessage(toolCallId: 'second', name: 'b', content: 'B'),
          PromptToolMessage(toolCallId: 'missing', name: 'x', content: 'X'),
          PromptToolMessage(toolCallId: 'first', name: 'a', content: 'A'),
          PromptAssistantMessage(content: 'Boundary.'),
        ],
      );

      final first = prompt.indexOf('<|im_start|>tool\nB\n');
      final second = prompt.indexOf('<|im_start|>tool\nX\n');
      final third = prompt.indexOf('<|im_start|>tool\nA\n');
      expect(first, lessThan(second));
      expect(second, lessThan(third));
      expect(third, lessThan(prompt.indexOf('Boundary.')));
    });

    test('does not match tool results against an older assistant turn', () {
      final prompt = format(
        messages: const [
          PromptAssistantMessage(
            toolCalls: [
              ToolCallDefault(id: 'first', name: 'a', arguments: {}),
              ToolCallDefault(id: 'second', name: 'b', arguments: {}),
            ],
          ),
          PromptAssistantMessage(content: 'No calls here.'),
          PromptToolMessage(toolCallId: 'second', name: 'b', content: 'B'),
          PromptToolMessage(toolCallId: 'first', name: 'a', content: 'A'),
        ],
      );

      expect(
        prompt.indexOf('<|im_start|>tool\nB\n'),
        lessThan(prompt.indexOf('<|im_start|>tool\nA\n')),
      );
    });

    test('joins adjacent XML tool calls without added separators', () {
      final prompt = formatter.format(
        messages: const [
          PromptAssistantMessage(
            toolCalls: [
              ToolCallDefault(
                id: '1',
                name: 'search',
                arguments: {
                  'query': 'cows',
                  'filters': ['farm'],
                  'limit': 2,
                  'fresh': true,
                  'optional': null,
                },
              ),
              ToolCallDefault(id: '2', name: 'fetch', arguments: {}),
            ],
          ),
        ],
        tools: const [],
        reasoningMode: 'high',
      );

      expect(
        prompt,
        contains(
          '<think></think><tool_call>\n'
          '<function=search>\n'
          '<parameter=query>\ncows\n</parameter>\n'
          '<parameter=filters>\n["farm"]\n</parameter>\n'
          '<parameter=limit>\n2\n</parameter>\n'
          '<parameter=fresh>\ntrue\n</parameter>\n'
          '<parameter=optional>\nnull\n</parameter>\n'
          '</function>\n</tool_call><tool_call>\n'
          '<function=fetch>\n</function>\n</tool_call><|im_end|>\n',
        ),
      );
    });

    test('uses ChatML stops and adds BOS', () {
      expect(formatter.stopSequences, ['<|im_end|>', '<|im_start|>']);
      expect(formatter.addBos, isTrue);
    });
  });
}
