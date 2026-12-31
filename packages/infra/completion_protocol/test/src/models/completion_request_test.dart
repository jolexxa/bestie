import 'dart:typed_data';

import 'package:completion_protocol/completion_protocol.dart';
import 'package:test/test.dart';

void main() {
  test('a prompt snapshot owns its tools, schema, history and arguments', () {
    final choices = ['x', 'y'];
    final parameters = <String, Object?>{
      'properties': <Object?, Object?>{
        'choice': {'enum': choices},
      },
    };
    final arguments = <String, Object?>{'choice': 'x'};
    final calls = [
      CompletionToolCall(
        id: '1',
        name: 'choose',
        arguments: arguments,
        rawArguments: '{"choice":"x"}',
      ),
    ];
    final tools = [
      CompletionTool(
        name: 'choose',
        description: 'Pick',
        parameters: parameters,
      ),
    ];
    final messages = <CompletionMessage>[
      const CompletionSystemMessage('Instructions'),
      CompletionAssistantMessage(
        text: 'Picking',
        reasoning: 'Why',
        toolCalls: calls,
      ),
    ];
    final stops = ['stop'];
    final snapshot = CompletionRequest(
      model: 'model',
      messages: messages,
      tools: tools,
      stopSequences: stops,
    ).snapshot();

    choices.clear();
    parameters.clear();
    arguments.clear();
    calls.clear();
    tools.clear();
    messages.clear();
    stops.clear();

    expect(snapshot.stopSequences, ['stop']);
    expect(snapshot.tools.single.name, 'choose');
    expect(snapshot.tools.single.description, 'Pick');
    expect(snapshot.tools.single.parameters, {
      'properties': {
        'choice': {
          'enum': ['x', 'y'],
        },
      },
    });
    expect(
      (snapshot.messages.first as CompletionSystemMessage).text,
      'Instructions',
    );
    final reply = snapshot.messages.last as CompletionAssistantMessage;
    expect(reply.text, 'Picking');
    expect(reply.reasoning, 'Why');
    final call = reply.toolCalls.single;
    expect(call.id, '1');
    expect(call.name, 'choose');
    expect(call.arguments, {'choice': 'x'});
    expect(call.rawArguments, '{"choice":"x"}');
    expect(call.arguments.clear, throwsUnsupportedError);
    expect(reply.toolCalls.clear, throwsUnsupportedError);
    expect(snapshot.messages.clear, throwsUnsupportedError);
    expect(snapshot.tools.single.parameters.clear, throwsUnsupportedError);
    expect(snapshot.tools.clear, throwsUnsupportedError);
    expect(snapshot.stopSequences.clear, throwsUnsupportedError);
  });

  test('appending preserves the fallback, model settings and image bytes', () {
    final image = PromptImage(Uint8List.fromList([1, 2, 3]));
    final base = CompletionRequest(
      model: 'model',
      messages: [
        CompletionToolResultMessage.parts(
          toolCallId: '1',
          name: 'view',
          parts: [image],
        ),
      ],
      tools: const [
        CompletionTool(name: 'view', description: 'View', parameters: {}),
      ],
      sampling: const CompletionSampling(maxOutputTokens: 64),
      reasoning: const CompletionReasoningEnabled(),
      stopSequences: const ['stop'],
      agent: const AgentIdentity(id: 'sub', kind: AgentIdentityKind.subagent),
      compactionRatio: 0.5,
    ).snapshot();
    final candidate = base.appending([const CompletionUserMessage('extra')]);

    expect(base.messages, hasLength(1));
    expect(candidate.messages, hasLength(2));
    final result = candidate.messages.first as CompletionToolResultMessage;
    expect(result.parts.single, same(image));
    expect((candidate.messages.last as CompletionUserMessage).text, 'extra');
    expect(candidate.messages.clear, throwsUnsupportedError);
    expect(candidate.model, 'model');
    expect(candidate.tools.single.name, 'view');
    expect(candidate.sampling.maxOutputTokens, 64);
    expect(candidate.reasoning, isA<CompletionReasoningEnabled>());
    expect(candidate.stopSequences, ['stop']);
    expect(candidate.agent?.id, 'sub');
    expect(candidate.compactionRatio, 0.5);
  });
}
