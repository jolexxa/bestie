import 'dart:convert';

import 'package:clock/clock.dart';
import 'package:engine_protocol/engine_protocol.dart';
import 'package:engine_templates/src/formatters/prompt_buffer.dart';
import 'package:engine_templates/src/formatters/prompt_formatter.dart';
import 'package:engine_templates/src/formatters/prompt_message_formatting.dart';
import 'package:engine_templates/src/formatters/prompt_tool.dart';
import 'package:tool_protocol/tool_protocol.dart';

/// Meta Muse Glimmer 1.5 recipient-based chat format.
final class MuseGlimmerPromptFormatter extends ImagePromptFormatter {
  const MuseGlimmerPromptFormatter();

  @override
  bool get addBos => true;

  @override
  List<String> get stopSequences => const ['<|eot|>'];

  @override
  List<PromptPart> formatParts({
    required List<PromptMessage> messages,
    required List<PromptTool> tools,
    required String reasoningMode,
    String? assistantPrefill,
  }) {
    final strength = switch (reasoningMode) {
      'low' => 8,
      'medium' => 32,
      'high' => 256,
      'xhigh' || '' => 512,
      _ => throw ArgumentError.value(reasoningMode, 'reasoningMode'),
    };
    final hasInstructions = messages.firstOrNull?.isSystemLike ?? false;
    final instructions = hasInstructions
        ? _escape(messages.first.content)
              .replaceAll('Reasoning effort', 'Reasoning strength')
              .replaceAll('Reasoning Effort', 'Reasoning Strength')
              .replaceAll('reasoning effort', 'reasoning strength')
              .replaceAll('REASONING EFFORT', 'REASONING STRENGTH')
        : '';
    final date = clock.now().toIso8601String().split('T').first;
    final system = [
      'You are an open source large language model trained by Meta Superintelligence Labs',
      'Knowledge cutoff: 2026-02-28.',
      'Current date: $date.',
      if (instructions.isNotEmpty) instructions,
      if (tools.isNotEmpty) _toolDefinitions(tools),
      if (!instructions.toLowerCase().contains('reasoning strength:'))
        'Reasoning strength: $strength.',
      _recipients(tools),
    ].join('\n\n');
    final out = PromptBuffer()
      ..write('<|start|>system<|message|>$system<|eot|>');
    final names = <String, String>{};
    for (var i = hasInstructions ? 1 : 0; i < messages.length; i++) {
      final message = messages[i];
      switch (message) {
        case PromptSystemMessage() || PromptDeveloperMessage():
          final role = message is PromptDeveloperMessage
              ? 'developer'
              : message.chatMlRole;
          out.write(
            '<|start|>$role<|message|>${_escape(message.content)}<|eot|>',
          );
        case PromptUserMessage():
          out
            ..write('<|start|>user<|message|>')
            ..writeParts(message.parts, escape: _escape)
            ..write('<|eot|>');
        case PromptToolMessage(:final name, :final toolCallId):
          final tool = name.isNotEmpty ? name : names[toolCallId] ?? toolCallId;
          if (tool.isEmpty) {
            throw ArgumentError('Missing tool name and call ID');
          }
          out
            ..write(
              '<|start|>tool ${_header(tool)}<|message|><tool_output name="${_attr(tool)}">\n',
            )
            ..writeParts(message.parts, escape: _escape)
            ..write('\n</tool_output><|eot|>');
        case PromptAssistantMessage(:final reasoning, :final toolCalls):
          void send(String recipient, String text, {bool end = false}) {
            out.write(
              '<|start|>assistant to=${_header(recipient)}<|message|>$text${end ? '<|eot|>' : '<|eom|>'}',
            );
          }
          final body = _escape(message.content);
          final thinking = reasoning != null && reasoning.isNotEmpty;
          if (thinking) send('self', _escape(reasoning));
          if (toolCalls.isEmpty) {
            if (body.isNotEmpty || !thinking) send('user', body, end: true);
          } else {
            if (body.isNotEmpty) send('commentary', body);
            final continues =
                i + 1 < messages.length &&
                messages[i + 1] is PromptAssistantMessage;
            for (var j = 0; j < toolCalls.length; j++) {
              final call = toolCalls[j];
              names[call.id] = call.name;
              send(
                call.name,
                _invoke(call),
                end: !continues && j == toolCalls.length - 1,
              );
            }
          }
      }
    }
    out.write('<|start|>assistant');
    if (assistantPrefill != null && assistantPrefill.isNotEmpty) {
      out.write(' to=user<|message|>${_escape(assistantPrefill)}');
    }
    return out.finish();
  }
}

String _escape(String text) => text
    .replaceAll('<|', '< |')
    .replaceAll('<image>', '< image>')
    .replaceAll('<video>', '< video>');
String _header(String text) => _escape(text).replaceAll(RegExp(r'[\r\n]'), ' ');
String _attr(String text) => _header(text)
    .replaceAll('&', '&amp;')
    .replaceAll('"', '&quot;')
    .replaceAll("'", '&#39;')
    .replaceAll('<', '&lt;')
    .replaceAll('>', '&gt;');

/// Match the template's JSON separators without altering string contents.
String _json(Object? value) => switch (value) {
  Map<String, Object?>() =>
    '{${value.entries.map((e) => '${_json(e.key)}: ${_json(e.value)}').join(', ')}}',
  List<Object?>() => '[${value.map(_json).join(', ')}]',
  _ => _escape(jsonEncode(value)),
};

String _invoke(ToolCall call) => [
  '<atem:function_calls>',
  '<atem:invoke name="${_attr(call.name)}">',
  for (final MapEntry(:key, :value) in call.arguments.entries)
    '<atem:parameter name="${_attr(key)}">${value is String ? _escape(value) : _json(value)}</atem:parameter>',
  '</atem:invoke>',
  '</atem:function_calls>',
].join('\n');

String _recipients(List<PromptTool> tools) => [
  'Use the appropriate recipient for each message:\n',
  '- "self": private reasoning and tool planning.',
  '- "commentary": user-visible intermediate updates while the assistant will continue working, including messages sent to the user before or between tool calls.',
  if (tools.isNotEmpty)
    '- "tool" or "[tool name]": the name of the tool to call.',
  '- "user": messages that end the assistant turn, such as a completed response or clarification question that waits for the user\'s reply; do not use for pre-tool updates or partial responses.\n',
  '# Valid recipients: "self", "commentary", ${tools.isEmpty ? '' : '"[func_name] (e.g., ${_header(tools.first.name)})", '}"user".',
].join('\n');

String _schema(PromptTool tool) => _json({
  'name': tool.name,
  'description': tool.description,
  'parameters': {
    if (tool.parameters.isEmpty) ...{
      'type': 'object',
      'properties': <String, Object?>{},
    },
    ...tool.parameters,
    if (!tool.parameters.containsKey('additionalProperties'))
      'additionalProperties': false,
  },
});

String _toolDefinitions(List<PromptTool> tools) =>
    '''
In this environment you have access to a set of tools you can use to answer the user's question.

You can invoke a function by writing a "<atem:function_calls>" block like the following:
<atem:function_calls>
<atem:invoke name="\$FUNCTION_NAME">
<atem:parameter name="\$PARAMETER_NAME">\$PARAMETER_VALUE</atem:parameter>
...
</atem:invoke>
</atem:function_calls>

String and scalar parameters should be specified as is, while lists and objects should use JSON format. Note that spaces for string values are not stripped. The output is not expected to be valid XML and is parsed with regular expressions.
Here are the functions available in JSONSchema format:
// Tool metadata
{"name": "", "description": ""}
// Function schemas
${tools.map(_schema).join('\n')}

Here are examples of how to call functions in the tool set. To make parallel tool calls, emit each call as its own message (one tool call per message) in consecutive messages, as shown below:
(If the tool namespace is not specified, invoke the function directly as `example_function_name_1` rather than `example_tool_name_1.example_function_name_1`)

to=example_tool_name_1.example_function_name_1

<atem:function_calls>
<atem:invoke name="example_tool_name_1.example_function_name_1">
<atem:parameter name="example_parameter_1">value_1</atem:parameter>
</atem:invoke>
</atem:function_calls>

to=example_tool_name_2.example_function_name_2

<atem:function_calls>
<atem:invoke name="example_tool_name_2.example_function_name_2">
<atem:parameter name="example_parameter_2">This is the value for the second parameter
that can span
"multiple" lines
</atem:parameter>
<atem:parameter name="example_parameter_3">value_3</atem:parameter>
</atem:invoke>
</atem:function_calls>

Tool Use Constraints:
You can only invoke one tool call in a single message. To invoke multiple tools in parallel, emit them across separate messages in the same assistant turn, one per message.''';
