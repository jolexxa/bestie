import 'dart:typed_data';

import 'package:engine_protocol/engine_protocol.dart';
import 'package:engine_templates/engine_templates.dart';
import 'package:test/test.dart';
import 'package:tool_protocol/tool_protocol.dart';

void main() {
  final a = PromptImage(Uint8List.fromList([1]));
  final b = PromptImage(Uint8List.fromList([2]));
  const qwen = Qwen4ExpPromptFormatter();
  const muse = MuseGlimmerPromptFormatter();

  test('Qwen preserves literal text, ordered images and assistant suffix', () {
    final source = <PromptPart>[
      const PromptText('<image>'),
      a,
      b,
      const PromptText('after'),
    ];
    final user = PromptUserMessage.parts(source);
    source.clear();
    expect(user.hasImages, isTrue);
    expect(() => user.content, throwsUnsupportedError);
    expect(
      () =>
          qwen.format(messages: [user], tools: const [], reasoningMode: 'off'),
      throwsUnsupportedError,
    );
    final parts = qwen.formatParts(
      messages: [user],
      tools: const [],
      reasoningMode: 'off',
    );
    expect(parts, hasLength(4));
    expect(
      (parts.first as PromptText).text,
      endsWith('<|im_start|>user\n<image>'),
    );
    expect(parts.sublist(1, 3), [a, b]);
    expect(
      (parts.last as PromptText).text,
      'after<|im_end|>\n<|im_start|>assistant\n<think></think>',
    );
  });

  test('Qwen tool results keep images when restored to call order', () {
    final parts = qwen.formatParts(
      messages: [
        const PromptAssistantMessage(
          toolCalls: [
            ToolCallDefault(id: 'one', name: 'view', arguments: {}),
            ToolCallDefault(id: 'two', name: 'view', arguments: {}),
          ],
        ),
        PromptToolMessage.parts(toolCallId: 'two', name: 'view', parts: [b]),
        PromptToolMessage.parts(toolCallId: 'one', name: 'view', parts: [a]),
      ],
      tools: const [],
      reasoningMode: 'off',
    );
    expect(parts.whereType<PromptImage>(), [a, b]);
    expect((parts[2] as PromptText).text, '\n<|im_end|>\n<|im_start|>tool\n');
  });

  test('Muse escapes adjacent text before wrapping user and tool parts', () {
    final parts = muse.formatParts(
      messages: [
        PromptUserMessage.parts([
          const PromptText('<im'),
          const PromptText('age>'),
          a,
        ]),
        PromptToolMessage.parts(
          toolCallId: 'one',
          name: 'view',
          parts: [b, const PromptText('<|x')],
        ),
      ],
      tools: const [],
      reasoningMode: 'low',
    );
    expect(parts.whereType<PromptImage>(), [a, b]);
    expect(
      (parts.first as PromptText).text,
      endsWith('<|start|>user<|message|>< image>'),
    );
    expect(
      (parts[2] as PromptText).text,
      contains('<tool_output name="view">\n'),
    );
    expect((parts.last as PromptText).text, startsWith('< |x\n</tool_output>'));
  });

  test('plain text remains available to other profiles', () {
    final message = PromptUserMessage.parts(const [
      PromptText('a'),
      PromptText('b'),
    ]);
    expect(message.hasImages, isFalse);
    expect(message.content, 'ab');
    expect(PromptUserMessage.parts(const []).content, isEmpty);
    expect(const PromptUserMessage('text').hasImages, isFalse);
  });
}
