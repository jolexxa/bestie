import 'package:engine_templates/engine_templates.dart';
import 'package:test/test.dart';

import 'formatter_golden_fixtures.dart';

void main() {
  group('Qwen4ExpPromptFormatter golden', () {
    test('matches representative tool conversation exactly', () {
      final prompt = const Qwen4ExpPromptFormatter().format(
        messages: goldenMessages,
        tools: const [goldenTool],
        reasoningMode: 'high',
      );

      final expected = goldenLines([
        '<|im_start|>system',
        'Reasoning effort is set to high.',
        '',
        '# Tools',
        '',
        'You may call one or more functions to assist with the user query.',
        '',
        'You are provided with function signatures within <tools></tools> XML tags:',
        '<tools>',
        goldenLine([
          '{"type":"function","function":{"name":"search_web",',
          '"description":"Search the web","parameters":{"type":"object",',
          '"properties":{"query":{"type":"string",',
          '"description":"Search query"},"limit":{"type":"integer",',
          '"description":"Max results"}},"required":["query"]}}}',
        ]),
        '</tools>',
        '',
        'If you choose to call a function, use exactly this format:',
        '<tool_call>',
        '<function={function-name}>',
        '<parameter={parameter-name}>',
        '{parameter-value}',
        '</parameter>',
        '</function>',
        '</tool_call><|im_end|>',
        '<|im_start|>system',
        'You are helpful.<|im_end|>',
        '<|im_start|>user',
        'Find facts about cows.<|im_end|>',
        '<|im_start|>assistant',
        '<think>Need current facts.</think>I will search.<tool_call>',
        '<function=search_web>',
        '<parameter=query>',
        'cows',
        '</parameter>',
        '<parameter=limit>',
        '2',
        '</parameter>',
        '</function>',
        '</tool_call><|im_end|>',
        '<|im_start|>tool',
        'Cows are domesticated bovines.',
        '<|im_end|>',
        '<|im_start|>assistant',
        '<think></think>Cows are domesticated bovines.<|im_end|>',
        '<|im_start|>assistant',
        '<think>',
      ]);

      expect(prompt, expected);
    });
  });
}
