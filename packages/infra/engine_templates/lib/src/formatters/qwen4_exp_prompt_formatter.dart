import 'dart:convert';

import 'package:engine_protocol/engine_protocol.dart';
import 'package:engine_templates/src/formatters/prompt_buffer.dart';
import 'package:engine_templates/src/formatters/prompt_formatter.dart';
import 'package:engine_templates/src/formatters/prompt_message_formatting.dart';
import 'package:engine_templates/src/formatters/prompt_tool.dart';

/// The Qwen4 experimental chat template.
///
/// The template always starts with an effort declaration, preserves assistant
/// reasoning in history, uses native tool turns, and writes XML tool calls.
final class Qwen4ExpPromptFormatter extends ImagePromptFormatter {
  const Qwen4ExpPromptFormatter();

  @override
  List<PromptPart> formatParts({
    required List<PromptMessage> messages,
    required List<PromptTool> tools,
    required String reasoningMode,
    String? assistantPrefill,
  }) {
    final effort = switch (reasoningMode) {
      'off' || 'low' || 'xhigh' => reasoningMode,
      _ => 'high',
    };
    final buffer = PromptBuffer()
      ..write('<|im_start|>system\nReasoning effort is set to $effort.');
    if (tools.isNotEmpty) {
      buffer.write(
        '\n\n# Tools\n\nYou may call one or more functions to assist with the '
        'user query.\n\nYou are provided with function signatures within '
        '<tools></tools> XML tags:\n<tools>\n',
      );
      for (final tool in tools) {
        buffer
          ..write(jsonEncode(_toolDeclaration(tool)))
          ..write('\n');
      }
      buffer.write(
        '</tools>\n\nIf you choose to call a function, use exactly this '
        'format:\n'
        '<tool_call>\n'
        '<function={function-name}>\n'
        '<parameter={parameter-name}>\n'
        '{parameter-value}\n'
        '</parameter>\n'
        '</function>\n'
        '</tool_call>',
      );
    }
    buffer.write('<|im_end|>\n');

    for (final message in _ordered(messages)) {
      switch (message) {
        case PromptSystemMessage() || PromptDeveloperMessage():
          _writeTurn(buffer, 'system', message.content);
        case PromptUserMessage():
          buffer
            ..write('<|im_start|>user\n')
            ..writeParts(message.parts)
            ..write('<|im_end|>\n');
        case PromptAssistantMessage():
          _writeAssistant(buffer, message);
        case PromptToolMessage():
          buffer
            ..write('<|im_start|>tool\n')
            ..writeParts(message.parts)
            ..write('\n<|im_end|>\n');
      }
    }

    buffer.write('<|im_start|>assistant\n<think>');
    if (effort == 'off') buffer.write('</think>');
    buffer.write(assistantPrefill ?? '');
    return buffer.finish();
  }

  static Iterable<PromptMessage> _ordered(
    List<PromptMessage> messages,
  ) sync* {
    var pending = <PromptToolMessage>[];
    var assistant = const PromptAssistantMessage();
    for (final message in messages) {
      if (message is PromptToolMessage) {
        pending.add(message);
        continue;
      }
      if (pending.isNotEmpty) {
        yield* _toolResults(assistant, pending);
        pending = [];
      }
      if (message is PromptAssistantMessage) assistant = message;
      yield message;
    }
    if (pending.isNotEmpty) yield* _toolResults(assistant, pending);
  }

  static Iterable<PromptToolMessage> _toolResults(
    PromptAssistantMessage assistant,
    List<PromptToolMessage> results,
  ) {
    final byCall = {
      for (final call in assistant.toolCalls) call.id: <PromptToolMessage>[],
    };
    for (final result in results) {
      final group = byCall[result.toolCallId];
      if (group == null) return results;
      group.add(result);
    }
    return byCall.values.expand((group) => group);
  }

  static void _writeTurn(PromptBuffer buffer, String role, String content) {
    buffer
      ..write('<|im_start|>$role\n')
      ..write(content)
      ..write('<|im_end|>\n');
  }

  static void _writeAssistant(
    PromptBuffer buffer,
    PromptAssistantMessage message,
  ) {
    buffer
      ..write('<|im_start|>assistant\n<think>')
      ..write((message.reasoning ?? '').trim())
      ..write('</think>')
      ..write(message.content.trim());
    for (final call in message.toolCalls) {
      buffer
        ..write('<tool_call>\n<function=')
        ..write(call.name)
        ..write('>\n');
      for (final argument in call.arguments.entries) {
        final value = argument.value;
        buffer
          ..write('<parameter=')
          ..write(argument.key)
          ..write('>\n')
          ..write(value is String ? value : jsonEncode(value))
          ..write('\n</parameter>\n');
      }
      buffer.write('</function>\n</tool_call>');
    }
    buffer.write('<|im_end|>\n');
  }

  static Map<String, Object?> _toolDeclaration(PromptTool tool) =>
      <String, Object?>{
        'type': 'function',
        'function': <String, Object?>{
          'name': tool.name,
          'description': tool.description,
          'parameters': tool.parameters,
        },
      };

  @override
  bool prefillsReasoning(String reasoningMode) => reasoningMode != 'off';

  @override
  List<String> get stopSequences => const ['<|im_end|>', '<|im_start|>'];

  @override
  bool get addBos => true;
}
