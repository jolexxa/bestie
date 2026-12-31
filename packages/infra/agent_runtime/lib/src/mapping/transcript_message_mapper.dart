import 'dart:convert';

import 'package:agent_runtime_protocol/agent_runtime_protocol.dart';
import 'package:completion_protocol/completion_protocol.dart';

/// Projects the transcript window after the latest summary checkpoint into
/// the messages a chat completion expects.
final class TranscriptMessageMapper {
  const TranscriptMessageMapper();

  List<CompletionMessage> map({
    required Transcript transcript,
    required String systemPrompt,
    Map<TranscriptEntryId, List<PromptPart>> images = const {},
  }) {
    final window = transcript.activeWindow;
    final systemText = _joinText(
      window
          .where((entry) => entry.role == Role.system)
          .expand((entry) => entry.blocks)
          .map(_plainText),
    );
    final synthesizedSystemPrompt = _appendText(systemPrompt, systemText);
    final messages = <CompletionMessage>[
      if (synthesizedSystemPrompt.isNotEmpty)
        CompletionSystemMessage(synthesizedSystemPrompt),
    ];
    for (final entry in window) {
      switch (entry.role) {
        case Role.system:
          final summary = _joinText(
            entry.blocks.whereType<TranscriptSummaryBlock>().map(
              (block) => block.text,
            ),
          );
          if (summary.isNotEmpty) {
            messages.add(
              CompletionUserMessage(composeCompactionMemoryText(summary)),
            );
          }
        case Role.user:
          messages.add(userMessage(entry));
        case Role.assistant:
          messages.add(_assistantMessage(entry));
        case Role.tool:
          messages.add(_toolMessage(entry, images[entry.id]));
      }
    }
    return messages;
  }

  CompletionUserMessage userMessage(TranscriptEntry entry) =>
      CompletionUserMessage(_joinText(entry.blocks.map(_plainText)));

  CompletionAssistantMessage _assistantMessage(TranscriptEntry entry) =>
      CompletionAssistantMessage(
        text: _joinText(entry.blocks.map(_plainText)),
        reasoning: _joinText(
          entry.reasoningBlocks.map((block) => block.text),
        ).nullIfEmpty,
        toolCalls: [
          for (final block in entry.toolCallBlocks)
            CompletionToolCall(
              id: block.toolCall.id,
              name: block.toolCall.name,
              arguments: block.toolCall.arguments,
              rawArguments: jsonEncode(block.toolCall.arguments),
            ),
        ],
      );

  CompletionToolResultMessage _toolMessage(
    TranscriptEntry entry,
    List<PromptPart>? images,
  ) {
    final response = entry.toolResponseBlocks.firstOrNull?.response;
    if (response == null) {
      return const CompletionToolResultMessage(
        toolCallId: '',
        name: '',
        content: 'Tool response was unavailable.',
        isError: true,
      );
    }
    if (response is ToolCallSucceeded && response.images.isNotEmpty) {
      return CompletionToolResultMessage.parts(
        toolCallId: response.callId,
        name: response.toolName,
        parts: [
          PromptText(response.content),
          if (images == null)
            const PromptText('\n[Image omitted for text-only model.]')
          else
            ...images,
        ],
      );
    }
    return CompletionToolResultMessage(
      toolCallId: response.callId,
      name: response.toolName,
      content: response.modelText,
      isError: response is ToolCallFailed || response is ToolCallCanceled,
    );
  }

  static String _plainText(TranscriptBlock block) => switch (block) {
    TranscriptParagraphBlock(:final text) => text,
    TranscriptToolOutputBlock(:final text) => text,
    _ => '',
  };

  static String _joinText(Iterable<String> parts) =>
      parts.where((text) => text.isNotEmpty).join();

  static String _appendText(String first, String second) {
    if (first.isEmpty) return second;
    if (second.isEmpty) return first;
    return '$first\n\n$second';
  }
}

extension on String {
  String? get nullIfEmpty => isEmpty ? null : this;
}
