import 'package:completion_protocol/src/models/completion_tool_call.dart';
import 'package:meta/meta.dart';
import 'package:prompt_content_protocol/prompt_content_protocol.dart';

/// One entry of the conversation sent to the model.
@immutable
sealed class CompletionMessage {
  const CompletionMessage();
}

final class CompletionSystemMessage extends CompletionMessage {
  const CompletionSystemMessage(this.text);

  final String text;
}

sealed class CompletionContentMessage extends CompletionMessage {
  const CompletionContentMessage.text(String text)
    : _text = text,
      _parts = null;

  CompletionContentMessage.parts(Iterable<PromptPart> parts)
    : _text = null,
      _parts = List.unmodifiable(parts);

  final String? _text;
  final List<PromptPart>? _parts;

  List<PromptPart> get parts => _parts ?? [PromptText(_text!)];
  bool get hasImages => _parts?.any((p) => p is PromptImage) ?? false;

  String get _plainText =>
      _text ??
      parts
          .map(
            (p) => switch (p) {
              PromptText(:final text) => text,
              PromptImage() => throw UnsupportedError(
                'Image content requires ordered parts.',
              ),
            },
          )
          .join();
}

final class CompletionUserMessage extends CompletionContentMessage {
  const CompletionUserMessage(super.text) : super.text();
  CompletionUserMessage.parts(super.parts) : super.parts();

  String get text => _plainText;
}

final class CompletionAssistantMessage extends CompletionMessage {
  const CompletionAssistantMessage({
    required this.text,
    this.reasoning,
    this.toolCalls = const [],
  });

  final String text;

  /// Visible reasoning text the model produced before answering.
  final String? reasoning;

  final List<CompletionToolCall> toolCalls;
}

final class CompletionToolResultMessage extends CompletionContentMessage {
  const CompletionToolResultMessage({
    required this.toolCallId,
    required this.name,
    required String content,
    this.isError = false,
  }) : super.text(content);

  CompletionToolResultMessage.parts({
    required this.toolCallId,
    required this.name,
    required Iterable<PromptPart> parts,
    this.isError = false,
  }) : super.parts(parts);

  final String toolCallId;

  final String name;

  String get content => _plainText;

  final bool isError;
}
