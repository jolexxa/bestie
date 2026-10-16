import 'dart:async';

import 'package:agent_repository/agent_repository.dart';
import 'package:bestie_tools_use_case/src/records/tool_record_attachment.dart';
import 'package:bestie_tools_use_case/src/tools_config_keys.dart';
import 'package:bestie_tools_use_case/src/tools_use_case.dart';
import 'package:config_repository/config_repository.dart';
import 'package:conversation_cache/conversation_cache.dart';
import 'package:conversation_protocol/conversation_protocol.dart';
import 'package:intentions/intentions.dart';
import 'package:tool_protocol/tool_protocol.dart';
import 'package:tool_record_repository/tool_record_repository.dart';

/// Keeps the text records of the newest settled calls warm for as long as
/// the primary stays in its conversation, and reads the rest on demand.
@PartOf(ToolsUseCase)
class ToolRecordIndex extends ConversationCache<String> {
  ToolRecordIndex({
    required AgentSession primary,
    required ToolRecordRepository records,
    required ConversationLayout layout,
    required ConfigKeyResolver config,
    required ToolsConfigKeys configKeys,
  }) : _primary = primary,
       _records = records,
       _layout = layout,
       _config = config,
       _configKeys = configKeys,
       super(
         conversation: primary.transcript.conversationId,
         conversations: primary.stream
             .map((_) => primary.transcript.conversationId)
             .distinct(),
       );

  final AgentSession _primary;
  final ToolRecordRepository _records;
  final ConversationLayout _layout;
  final ConfigKeyResolver _config;
  final ToolsConfigKeys _configKeys;

  @override
  int get capacity => _config.resolve(_configKeys.inspectorHistory.global);

  @override
  List<String> newestKeys() => [
    for (final callId in _primary.transcript.recordedCallIds())
      _layout.toolOutput(
        conversationId: conversation,
        agentId: primaryAgentSessionId,
        callId: callId,
      ),
  ];

  @override
  Future<String?> load(String key) => _records.textOf(key);

  /// Warms what [request] left on disk when [response] says it left a text
  /// record in the conversation being looked at.
  void settled(ToolCallRequest request, ToolCallResponse response) {
    if (disposed || request.conversationId != conversation) return;
    if (!response.contributions.any(_isRecord)) return;
    unawaited(fetch(request.outputPath));
  }

  static bool _isRecord(Contribution contribution) =>
      contribution is RecordContribution;

  /// What the call [callId] of [agentId] has to show of the text it left, as
  /// it is read back.
  Stream<ToolRecordAttachment> watch(
    String callId, {
    required String agentId,
  }) async* {
    final path = _layout.toolOutput(
      conversationId: conversation,
      agentId: agentId,
      callId: callId,
    );
    final warm = take(path);
    if (warm != null) {
      yield ToolRecordReady(warm);
      return;
    }
    final bytes = await _records.sizeOf(path);
    if (bytes == null) {
      yield const ToolRecordNone();
      return;
    }
    yield ToolRecordReading(bytes: bytes);
    yield* fetch(path).then(_attachmentOf).asStream();
  }

  static ToolRecordAttachment _attachmentOf(String? text) =>
      text == null ? const ToolRecordNone() : ToolRecordReady(text);
}
