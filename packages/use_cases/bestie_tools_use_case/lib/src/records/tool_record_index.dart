import 'dart:async';

import 'package:agent_repository/agent_repository.dart';
import 'package:bestie_tools_use_case/src/records/tool_record_attachment.dart';
import 'package:bestie_tools_use_case/src/tools_config_keys.dart';
import 'package:bestie_tools_use_case/src/tools_use_case.dart';
import 'package:config_repository/config_repository.dart';
import 'package:intentions/intentions.dart';
import 'package:lru_cache/lru_cache.dart';
import 'package:tool_protocol/tool_protocol.dart';

/// Keeps the text records of the newest settled calls warm for as long as
/// the primary stays in its conversation, and reads the rest on demand.
@PartOf(ToolsUseCase)
class ToolRecordIndex {
  ToolRecordIndex({
    required AgentRepository agents,
    required ConfigKeyResolver config,
    required ToolsConfigKeys configKeys,
  }) : _agents = agents,
       _config = config,
       _configKeys = configKeys,
       _conversation = agents.primaryConversationId {
    _conversations = agents.primaryConversationIds.listen(_enterConversation);
    unawaited(_prewarm(_conversation));
  }

  final AgentRepository _agents;
  final ConfigKeyResolver _config;
  final ToolsConfigKeys _configKeys;

  /// Settled calls' records by output path, most recently looked at last.
  late final LruCache<String, String> _warm = LruCache(capacity: _history);

  /// Reads in flight by output path, shared by everyone asking for one.
  final Map<String, Future<String?>> _reading = {};

  /// The conversation whose calls are addressable.
  String _conversation;

  late final StreamSubscription<String> _conversations;

  bool _disposed = false;

  /// How many settled calls to keep warm.
  int get _history => _config.resolve(_configKeys.inspectorHistory.global);

  /// Warms what [request] left on disk when [response] says it left a text
  /// record in the conversation being looked at.
  void settled(ToolCallRequest request, ToolCallResponse response) {
    if (_disposed || request.conversationId != _conversation) return;
    if (!response.contributions.any(_isRecord)) return;
    unawaited(
      _read(
        conversationId: request.conversationId,
        agentId: request.agentId,
        callId: request.call.id,
      ),
    );
  }

  static bool _isRecord(Contribution contribution) =>
      contribution is RecordContribution;

  /// Makes [id]'s calls the addressable ones, letting the last conversation's
  /// records go and warming as many of this one's newest as are kept.
  void _enterConversation(String id) {
    if (_conversation == id) return;
    _conversation = id;
    _warm
      ..clear()
      ..capacity = _history;
    unawaited(_prewarm(id));
  }

  /// Reads the newest records oldest first, so the newest ends up the most
  /// recently used.
  Future<void> _prewarm(String conversation) async {
    final newest = _agents.primaryRecordedCallIds().take(_warm.capacity);
    for (final callId in newest.toList().reversed) {
      if (_disposed || conversation != _conversation) return;
      await _read(
        conversationId: conversation,
        agentId: primaryAgentSessionId,
        callId: callId,
      );
    }
  }

  /// What the call [callId] of [agentId] has to show of the text it left, as
  /// it is read back.
  Stream<ToolRecordAttachment> watch(
    String callId, {
    required String agentId,
  }) async* {
    final conversationId = _conversation;
    final warm = _warm.take(
      _agents.toolOutputPath(
        conversationId: conversationId,
        agentId: agentId,
        callId: callId,
      ),
    );
    if (warm != null) {
      yield ToolRecordReady(warm);
      return;
    }
    final bytes = await _agents.toolOutputSize(
      conversationId: conversationId,
      agentId: agentId,
      callId: callId,
    );
    if (bytes == null) {
      yield const ToolRecordNone();
      return;
    }
    yield ToolRecordReading(bytes: bytes);
    yield* _read(
      conversationId: conversationId,
      agentId: agentId,
      callId: callId,
    ).then(_attachmentOf).asStream();
  }

  static ToolRecordAttachment _attachmentOf(String? text) =>
      text == null ? const ToolRecordNone() : ToolRecordReady(text);

  /// Reads the record of one call, once however many ask.
  Future<String?> _read({
    required String conversationId,
    required String agentId,
    required String callId,
  }) {
    final path = _agents.toolOutputPath(
      conversationId: conversationId,
      agentId: agentId,
      callId: callId,
    );
    return _reading.putIfAbsent(
      path,
      () => _load(
        path,
        conversationId: conversationId,
        agentId: agentId,
        callId: callId,
      ),
    );
  }

  Future<String?> _load(
    String path, {
    required String conversationId,
    required String agentId,
    required String callId,
  }) async {
    final text = await _agents.toolOutputText(
      conversationId: conversationId,
      agentId: agentId,
      callId: callId,
    );
    unawaited(_reading.remove(path));
    if (text != null && !_disposed) {
      _warm
        ..capacity = _history
        ..put(path, text);
    }
    return text;
  }

  Future<void> dispose() async {
    _disposed = true;
    await _conversations.cancel();
    _warm.clear();
  }
}
