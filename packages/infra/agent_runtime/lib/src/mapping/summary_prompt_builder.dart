import 'package:agent_runtime_protocol/agent_runtime_protocol.dart';

/// Renders the transcript window as the material the summarizer folds.
final class SummaryPromptBuilder {
  const SummaryPromptBuilder();

  String build({
    required List<TranscriptEntry> entries,
    required CompactionPromptContent content,
  }) {
    final buffer = StringBuffer()..writeln('<conversation>');
    final latest = entries.lastIndexWhere((entry) => entry.includeInSummary);
    for (var index = 0; index <= latest; index++) {
      final entry = entries[index];
      if (!entry.includeInSummary) continue;
      final isLatestTurn = index == latest;
      buffer.writeln(
        '${entry.role.name}: '
        '${_entryText(entry, keepReasoning: isLatestTurn)}',
      );
    }
    buffer
      ..writeln('</conversation>')
      ..writeln()
      ..write(content.format);
    final opening = content.prefill.trim();
    if (opening.isNotEmpty) {
      buffer
        ..writeln()
        ..write('Begin your reply with "$opening" and nothing before it.');
    }
    return buffer.toString();
  }

  static String _entryText(
    TranscriptEntry entry, {
    required bool keepReasoning,
  }) => entry.blocks
      .map((block) => _blockText(block, keepReasoning: keepReasoning))
      .where((text) => text.isNotEmpty)
      .join();

  static String _marker(ToolCallResponse response) =>
      response is ToolCallSucceeded && response.images.isNotEmpty
      ? ' [Image omitted from summary.]'
      : '';

  static String _blockText(
    TranscriptBlock block, {
    required bool keepReasoning,
  }) => switch (block) {
    TranscriptParagraphBlock(:final text) => text,
    TranscriptToolOutputBlock(:final text) => text,
    TranscriptReasoningBlock(:final text) => keepReasoning ? text : '',
    TranscriptSummaryBlock(:final text) => text,
    TranscriptToolCallBlock(:final toolCall) =>
      '<tool_call name="${toolCall.name}" id="${toolCall.id}" />',
    TranscriptToolCallResponseBlock(:final response) =>
      '<tool_response name="${response.toolName}" '
          'call_id="${response.callId}">${response.modelText}'
          '${_marker(response)}'
          '</tool_response>',
  };
}
