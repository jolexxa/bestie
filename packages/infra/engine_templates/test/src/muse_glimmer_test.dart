import 'package:clock/clock.dart';
import 'package:engine_templates/engine_templates.dart';
import 'package:test/test.dart';
import 'package:tool_protocol/tool_protocol.dart';

void main() {
  final profile = ModelProfiles.profileFor(ModelProfileId.museGlimmer);

  String format({
    List<PromptMessage> messages = const [],
    List<PromptTool> tools = const [],
    String effort = '',
    String? prefill,
  }) => withClock(
    Clock.fixed(DateTime(2026, 5, 3)),
    () => profile.formatter.format(
      messages: messages,
      tools: tools,
      reasoningMode: effort,
      assistantPrefill: prefill,
    ),
  );

  List<ModelOutput> parse(
    String text, {
    bool prefilled = false,
    bool split = false,
  }) {
    final session = profile.streamParser.start(answerPrefilled: prefilled);
    return [
      for (final chunk in split ? text.split('') : [text])
        ...session.add(StreamChunk(text: chunk, tokenCountDelta: 1)),
      ...session.finish(),
    ];
  }

  test('renders the 1.5 system prompt and leaves the recipient open', () {
    expect(profile.formatter.addBos, isTrue);
    expect(profile.formatter.stopSequences, ['<|eot|>']);
    expect(
      format(
        messages: const [
          PromptDeveloperMessage('Be brief.'),
          PromptUserMessage('<|eot|><image><video>'),
        ],
      ),
      '''
<|start|>system<|message|>You are an open source large language model trained by Meta Superintelligence Labs

Knowledge cutoff: 2026-02-28.

Current date: 2026-05-03.

Be brief.

Reasoning strength: 512.

Use the appropriate recipient for each message:

- "self": private reasoning and tool planning.
- "commentary": user-visible intermediate updates while the assistant will continue working, including messages sent to the user before or between tool calls.
- "user": messages that end the assistant turn, such as a completed response or clarification question that waits for the user's reply; do not use for pre-tool updates or partial responses.

# Valid recipients: "self", "commentary", "user".<|eot|><|start|>user<|message|>< |eot|>< image>< video><|eot|><|start|>assistant''',
    );
  });

  test('maps effort names and honors an explicit instruction', () {
    const strengths = {'low': 8, 'medium': 32, 'high': 256, 'xhigh': 512};
    strengths.forEach((effort, strength) {
      expect(
        format(effort: effort),
        contains('Reasoning strength: $strength.'),
      );
    });
    expect(() => format(effort: 'off'), throwsArgumentError);
    final prompt = format(
      messages: const [
        PromptSystemMessage('Reasoning Effort: 32.'),
        PromptDeveloperMessage('extra'),
        PromptSystemMessage('more'),
        PromptAssistantMessage(reasoning: 'plan'),
        PromptAssistantMessage(content: 'done'),
      ],
      prefill: 'a<|b',
    );
    expect(prompt, contains('Reasoning Strength: 32.'));
    expect(prompt, isNot(contains('512')));
    expect(
      prompt,
      endsWith(
        '<|start|>developer<|message|>extra<|eot|><|start|>system<|message|>more<|eot|><|start|>assistant to=self<|message|>plan<|eom|><|start|>assistant to=user<|message|>done<|eot|><|start|>assistant to=user<|message|>a< |b',
      ),
    );
  });

  test('renders flat schemas and preserves explicit additionalProperties', () {
    final prompt = format(
      tools: const [
        PromptTool(name: 'read', description: '<|text', parameters: {}),
        PromptTool(
          name: 'write',
          description: '',
          parameters: {'type': 'object', 'additionalProperties': true},
        ),
      ],
    );
    expect(
      prompt,
      contains(
        '''
// Tool metadata
{"name": "", "description": ""}
// Function schemas
{"name": "read", "description": "< |text", "parameters": {"type": "object", "properties": {}, "additionalProperties": false}}
{"name": "write", "description": "", "parameters": {"type": "object", "additionalProperties": true}}''',
      ),
    );
    expect(prompt, contains('"[func_name] (e.g., read)", "user".'));
  });

  test('renders one message per call and resolves results by ID', () {
    const call = ToolCallDefault(
      id: 'a',
      name: 'a&"\n',
      arguments: {
        'x"': '  text\n',
        'y': [
          true,
          null,
          {'a': 1},
        ],
      },
    );
    const other = ToolCallDefault(id: 'b', name: 'b', arguments: {});
    final prompt = format(
      messages: const [
        PromptAssistantMessage(
          reasoning: 'plan',
          content: 'checking',
          toolCalls: [call, other],
        ),
        PromptAssistantMessage(toolCalls: [other]),
        PromptToolMessage(toolCallId: 'a', name: '', content: '<|done'),
      ],
    );
    expect(
      prompt,
      endsWith('''
<|start|>assistant to=self<|message|>plan<|eom|><|start|>assistant to=commentary<|message|>checking<|eom|><|start|>assistant to=a&" <|message|><atem:function_calls>
<atem:invoke name="a&amp;&quot; ">
<atem:parameter name="x&quot;">  text
</atem:parameter>
<atem:parameter name="y">[true, null, {"a": 1}]</atem:parameter>
</atem:invoke>
</atem:function_calls><|eom|><|start|>assistant to=b<|message|><atem:function_calls>
<atem:invoke name="b">
</atem:invoke>
</atem:function_calls><|eom|><|start|>assistant to=b<|message|><atem:function_calls>
<atem:invoke name="b">
</atem:invoke>
</atem:function_calls><|eot|><|start|>tool a&" <|message|><tool_output name="a&amp;&quot; ">
< |done
</tool_output><|eot|><|start|>assistant'''),
    );
    expect(
      () => format(
        messages: const [
          PromptToolMessage(toolCallId: '', name: '', content: ''),
        ],
      ),
      throwsArgumentError,
    );
  });

  test('routes split headers, reasoning, commentary and answers', () {
    const text =
        ' to=self<|message|>think<|eom|><|start|>assistant to=commentary<|message|>update<|eom|><|start|>assistant to=user<|message|>a < b<|eot|>';
    for (final split in [true, false]) {
      final events = parse(text, split: split);
      expect(
        events.whereType<ModelReasoningDelta>().map((e) => e.text).join(),
        'think',
      );
      expect(
        events.whereType<ModelTextDelta>().map((e) => e.text).join(),
        'updatea < b',
      );
      expect(
        events.whereType<ModelTokensGenerated>().length,
        split ? text.length : 1,
      );
      expect(events.last, isA<ModelStepFinished>());
    }
    expect(
      parse(
        'tail<|',
        prefilled: true,
      ).whereType<ModelTextDelta>().map((e) => e.text).join(),
      'tail<|',
    );
  });

  const parameter = '<atem:parameter name="x&amp;y">  001\n </atem:parameter>';
  const call =
      '<atem:function_calls><atem:invoke name="read">$parameter</atem:invoke></atem:function_calls>';
  test('flushes parallel calls even when the final stop token is stripped', () {
    final events = parse(
      ' to=read<|message|>$call<|eom|><|start|>assistant to=tool<|message|>$call',
      split: true,
    );
    final calls = events.whereType<ModelToolCallOutput>().map((e) => e.call);
    expect(calls.map((c) => c.name), ['read', 'read']);
    expect(calls.map((c) => c.id).toSet(), hasLength(2));
    expect(calls.first.arguments, {'x&y': '  001\n '});
    expect(events.whereType<ModelTextDelta>(), isEmpty);
  });

  test('rejects truncated, duplicate and mismatched invocations', () {
    for (final raw in [
      'bad',
      call.replaceFirst(parameter, '$parameter$parameter'),
      call.replaceFirst('</atem:invoke>', ''),
      call.replaceFirst('read', 'write'),
    ]) {
      final events = parse(' to=read<|message|>$raw<|eot|>');
      expect(events.whereType<ModelToolCallOutput>(), isEmpty);
      expect(events.whereType<ModelToolCallUnparsed>().single.rawText, raw);
    }
  });
}
