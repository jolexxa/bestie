import 'dart:async';

import 'package:config_repository/config_repository.dart';
import 'package:conversation_cache/conversation_cache.dart';
import 'package:conversation_protocol/conversation_protocol.dart';
import 'package:intentions/intentions.dart';
import 'package:rxdart/rxdart.dart';
import 'package:tool_protocol/tool_protocol.dart';
import 'package:tool_record_repository/tool_record_repository.dart';
import 'package:tools_use_case/src/records/tool_record_attachment.dart';
import 'package:tools_use_case/src/tools_config_keys.dart';
import 'package:tools_use_case/src/tools_use_case.dart';

/// Text records selected by this open session.
@PartOf(ToolsUseCase)
class ToolRecordIndex extends ConversationCache<ToolOutput, String> {
  ToolRecordIndex({
    required ToolOutputAccess outputs,
    required ToolRecordRepository records,
    required ConversationLayout layout,
    required ConfigKeyResolver config,
    required ToolsConfigKeys configKeys,
  }) : _outputs = outputs,
       _records = records,
       _layout = layout,
       _config = config,
       _configKeys = configKeys;

  final ToolOutputAccess _outputs;
  final ToolRecordRepository _records;
  final ConversationLayout _layout;
  final ConfigKeyResolver _config;
  final ToolsConfigKeys _configKeys;

  @override
  int get capacity => _config.resolve(_configKeys.inspectorHistory.global);

  static bool _text(ToolOutput output) =>
      output.readableBytes != null && output.kind == ToolOutputKind.text;

  @override
  Iterable<ToolOutput> newestKeys() => _outputs.newest.where(_text);

  @override
  bool authorized(ToolOutput key) =>
      key.readableBytes != null &&
      _outputs.lookup(
            key.identity.agentId,
            key.identity.callId,
            kind: ToolOutputKind.text,
          ) ==
          key;

  @override
  Future<String?> load(ToolOutput key) => _records.textOf(
    _layout.toolOutput(key.identity),
    readableBytes: key.readableBytes!,
  );

  /// Capture the settled extent before the result is published.
  Future<int?> extent(ToolCallIdentity identity) =>
      _records.sizeOf(_layout.toolOutput(identity));

  void settled(ToolCallRequest request, ToolCallResponse response) {
    if (disposed || response.contribution is! RecordContribution) return;
    final key = _outputs.lookup(
      request.agentId,
      request.call.id,
      kind: ToolOutputKind.text,
    );
    if (key != null && key.identity == request.identity) {
      unawaited(fetch(key));
    }
  }

  Stream<ToolRecordAttachment> watch(
    String callId, {
    required String agentId,
  }) => _outputs.watch(agentId, callId).distinct().switchMap(_attachments);

  Stream<ToolRecordAttachment> _attachments(ToolOutput? key) async* {
    if (key == null || !current(key)) {
      yield const ToolRecordNone();
      return;
    }
    final warm = take(key);
    if (warm != null) {
      yield ToolRecordReady(warm);
      return;
    }
    yield ToolRecordReading(bytes: key.readableBytes!);
    yield* fetch(key).asStream().map(
      (text) => text == null || !current(key)
          ? const ToolRecordNone()
          : ToolRecordReady(text),
    );
  }
}
