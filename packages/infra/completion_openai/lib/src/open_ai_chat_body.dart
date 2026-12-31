import 'package:completion_openai/src/open_ai_dialect.dart';
import 'package:completion_protocol/completion_protocol.dart';
import 'package:openai_dart/openai_dart.dart' as openai;

/// Encodes a chat request with the configured provider's wire extensions.
abstract final class OpenAiChatBody {
  static Map<String, dynamic> text(
    CompletionRequest request,
    OpenAiExtensions extensions,
  ) => _toBody(request, extensions.body);

  static Future<OpenAiImageResult> images(
    OpenAiImageDialect writer,
    CompletionRequest request,
    OpenAiExtensions extensions,
  ) => writer.encodeImages(
    request,
    _toBody(request, extensions.body, includeMessages: false),
  );

  static Map<String, dynamic> _toBody(
    CompletionRequest request,
    Map<String, Object?> extraFields, {
    bool includeMessages = true,
  }) {
    final sampling = request.sampling;
    final typed = openai.ChatCompletionCreateRequest(
      model: request.model,
      messages: [
        if (includeMessages)
          for (final message in request.messages) _toMessage(message),
      ],
      tools: request.tools.isEmpty
          ? null
          : [
              for (final tool in request.tools)
                openai.Tool.function(
                  name: tool.name,
                  description: tool.description,
                  parameters: tool.parameters,
                ),
            ],
      temperature: sampling.temperature,
      topP: sampling.topP,
      frequencyPenalty: sampling.frequencyPenalty,
      presencePenalty: sampling.presencePenalty,
      seed: sampling.seed,
      maxCompletionTokens: sampling.maxOutputTokens,
      stop: request.stopSequences.isEmpty ? null : request.stopSequences,
      streamOptions: const openai.StreamOptions(includeUsage: true),
    );
    return {...typed.toJson(), ...extraFields, 'stream': true};
  }

  static Map<String, Object?> textMessage(CompletionMessage message) =>
      _toMessage(message).toJson();

  static openai.ChatMessage _toMessage(CompletionMessage message) =>
      switch (message) {
        CompletionSystemMessage(:final text) => openai.ChatMessage.system(text),
        CompletionUserMessage(:final text) => openai.ChatMessage.user(text),
        CompletionAssistantMessage(:final text, :final toolCalls) =>
          openai.AssistantMessage(
            content: text.isEmpty ? null : text,
            toolCalls: toolCalls.isEmpty
                ? null
                : [
                    for (final call in toolCalls)
                      openai.ToolCall.functionCall(
                        id: call.id,
                        call: openai.FunctionCall(
                          name: call.name,
                          arguments: call.rawArguments,
                        ),
                      ),
                  ],
          ),
        CompletionToolResultMessage(:final toolCallId, :final content) =>
          openai.ToolMessage(toolCallId: toolCallId, content: content),
      };
}
