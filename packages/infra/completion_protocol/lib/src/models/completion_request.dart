import 'package:completion_protocol/src/models/agent_identity.dart';
import 'package:completion_protocol/src/models/completion_message.dart';
import 'package:completion_protocol/src/models/completion_reasoning.dart';
import 'package:completion_protocol/src/models/completion_sampling.dart';
import 'package:completion_protocol/src/models/completion_tool.dart';
import 'package:completion_protocol/src/models/completion_tool_call.dart';
import 'package:meta/meta.dart';

/// Everything needed to ask a model for one streamed chat completion.
@immutable
final class CompletionRequest {
  const CompletionRequest({
    required this.model,
    required this.messages,
    this.tools = const [],
    this.sampling = const CompletionSampling(),
    this.reasoning = const CompletionReasoningDefault(),
    this.stopSequences = const [],
    this.agent,
    this.compactionRatio,
  });

  final String model;

  final List<CompletionMessage> messages;

  bool get hasImages => messages.whereType<CompletionContentMessage>().any(
    (message) => message.hasImages,
  );

  final List<CompletionTool> tools;

  final CompletionSampling sampling;

  final CompletionReasoning reasoning;

  final List<String> stopSequences;

  /// The agent asking, for endpoints that keep per-agent state.
  final AgentIdentity? agent;
  final double? compactionRatio;

  /// Retains the prompt across asynchronous work, sharing immutable content
  /// such as image bytes while freezing nested schemas and call arguments.
  CompletionRequest snapshot() => _copy(
    messages: List.unmodifiable(messages.map(_snapshotMessage)),
    tools: List.unmodifiable(
      tools.map(
        (tool) => CompletionTool(
          name: tool.name,
          description: tool.description,
          parameters: _freezeMap(tool.parameters),
        ),
      ),
    ),
    stopSequences: List.unmodifiable(stopSequences),
  );

  CompletionRequest appending(Iterable<CompletionMessage> extra) => _copy(
    messages: List.unmodifiable([...messages, ...extra]),
    tools: tools,
    stopSequences: stopSequences,
  );

  CompletionRequest _copy({
    required List<CompletionMessage> messages,
    required List<CompletionTool> tools,
    required List<String> stopSequences,
  }) => CompletionRequest(
    model: model,
    messages: messages,
    tools: tools,
    sampling: sampling,
    reasoning: reasoning,
    stopSequences: stopSequences,
    agent: agent,
    compactionRatio: compactionRatio,
  );
}

CompletionMessage _snapshotMessage(CompletionMessage message) =>
    switch (message) {
      CompletionAssistantMessage(
        :final text,
        :final reasoning,
        :final toolCalls,
      ) =>
        CompletionAssistantMessage(
          text: text,
          reasoning: reasoning,
          toolCalls: List.unmodifiable([
            for (final call in toolCalls)
              CompletionToolCall(
                id: call.id,
                name: call.name,
                arguments: _freezeMap(call.arguments),
                rawArguments: call.rawArguments,
              ),
          ]),
        ),
      CompletionSystemMessage() || CompletionContentMessage() => message,
    };

Map<String, Object?> _freezeMap(Map<Object?, Object?> source) =>
    Map.unmodifiable({
      for (final entry in source.entries)
        entry.key! as String: _freeze(entry.value),
    });

Object? _freeze(Object? value) => switch (value) {
  Map<Object?, Object?>() => _freezeMap(value),
  List<Object?>() => List<Object?>.unmodifiable(value.map(_freeze)),
  _ => value,
};
