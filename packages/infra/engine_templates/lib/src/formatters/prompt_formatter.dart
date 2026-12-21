import 'package:engine_protocol/engine_protocol.dart';
import 'package:engine_templates/src/formatters/prompt_buffer.dart';
import 'package:engine_templates/src/formatters/prompt_tool.dart';
import 'package:engine_templates/src/stream/stream_parser.dart';
import 'package:tool_protocol/tool_protocol.dart';

sealed class PromptMessage {
  const PromptMessage();
}

final class PromptSystemMessage extends PromptMessage {
  const PromptSystemMessage(this.content);

  final String content;
}

final class PromptDeveloperMessage extends PromptMessage {
  const PromptDeveloperMessage(this.content);

  final String content;
}

sealed class PromptContentMessage extends PromptMessage {
  const PromptContentMessage.text(String text) : _text = text, _parts = null;
  PromptContentMessage.parts(Iterable<PromptPart> parts)
    : _text = null,
      _parts = (PromptBuffer()..writeParts(parts)).finish();

  final String? _text;
  final List<PromptPart>? _parts;

  List<PromptPart> get parts => _parts ?? [PromptText(_text!)];
  bool get hasImages => _parts?.any((p) => p is PromptImage) ?? false;

  String get content => _text ?? _textOnly(_parts!);
}

final class PromptUserMessage extends PromptContentMessage {
  const PromptUserMessage(super.text) : super.text();
  PromptUserMessage.parts(super.parts) : super.parts();
}

final class PromptAssistantMessage extends PromptMessage {
  const PromptAssistantMessage({
    this.content = '',
    this.reasoning,
    this.toolCalls = const [],
  });

  final String content;
  final String? reasoning;
  final List<ToolCall> toolCalls;
}

final class PromptToolMessage extends PromptContentMessage {
  const PromptToolMessage({
    required this.toolCallId,
    required this.name,
    required String content,
    this.isError = false,
  }) : super.text(content);

  PromptToolMessage.parts({
    required this.toolCallId,
    required this.name,
    required Iterable<PromptPart> parts,
    this.isError = false,
  }) : super.parts(parts);

  final String toolCallId;
  final String name;
  final bool isError;
}

abstract class PromptFormatter {
  const PromptFormatter();

  String format({
    required List<PromptMessage> messages,
    required List<PromptTool> tools,
    required String reasoningMode,
    String? assistantPrefill,
  });

  /// Whether [format] ends the prompt inside an already-opened reasoning
  /// block for this mode, so the model's output stream begins mid-reasoning
  /// and never emits the opening think tag itself.
  bool prefillsReasoning(String reasoningMode) => false;

  List<String> get stopSequences;
  bool get addBos;
}

final class ModelProfile {
  const ModelProfile({
    required this.formatter,
    required this.streamParser,
    this.tags = const [],
  });

  final PromptFormatter formatter;
  final StreamParser streamParser;

  /// Tag strings used by stream assemblers to force chunk boundaries.
  final List<String> tags;
}

/// A profile with explicit positions for images in the rendered prompt.
abstract class ImagePromptFormatter extends PromptFormatter {
  const ImagePromptFormatter();

  List<PromptPart> formatParts({
    required List<PromptMessage> messages,
    required List<PromptTool> tools,
    required String reasoningMode,
    String? assistantPrefill,
  });

  @override
  String format({
    required List<PromptMessage> messages,
    required List<PromptTool> tools,
    required String reasoningMode,
    String? assistantPrefill,
  }) {
    final parts = formatParts(
      messages: messages,
      tools: tools,
      reasoningMode: reasoningMode,
      assistantPrefill: assistantPrefill,
    );
    return _textOnly(parts);
  }
}

String _textOnly(List<PromptPart> parts) => switch (parts) {
  [] => '',
  [PromptText(:final text)] => text,
  _ => throw UnsupportedError('An image prompt requires ordered parts.'),
};
