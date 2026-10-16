import 'dart:async';

import 'package:agent_repository/agent_repository.dart';
import 'package:bestie_shell_use_case/src/shell_call_attachment.dart';
import 'package:bestie_shell_use_case/src/shell_config_keys.dart';
import 'package:bestie_shell_use_case/src/shell_tools.dart';
import 'package:bestie_shell_use_case/src/shell_use_case.dart';
import 'package:config_repository/config_repository.dart';
import 'package:conversation_cache/conversation_cache.dart';
import 'package:conversation_protocol/conversation_protocol.dart';
import 'package:intentions/intentions.dart';
import 'package:rxdart/rxdart.dart';
import 'package:shell_repository/shell_repository.dart';
import 'package:tool_protocol/tool_protocol.dart';

/// Maps each agent shell to the tool call that ran it, and keeps what the
/// newest settled calls left on their terminals warm for as long as the
/// primary stays in its conversation.
@PartOf(ShellUseCase)
final class ShellCallIndex extends ConversationCache<RecordedShell> {
  ShellCallIndex({
    required ShellRepository repository,
    required AgentSession primary,
    required ConversationLayout layout,
    required ConfigKeyResolver config,
    required ShellConfigKeys configKeys,
  }) : _repository = repository,
       _primary = primary,
       _layout = layout,
       _config = config,
       _configKeys = configKeys,
       super(
         conversation: primary.transcript.conversationId,
         conversations: primary.stream
             .map((_) => primary.transcript.conversationId)
             .distinct(),
       );

  final ShellRepository _repository;
  final AgentSession _primary;
  final ConversationLayout _layout;
  final ConfigKeyResolver _config;
  final ShellConfigKeys _configKeys;

  /// The live shell each unfinished call runs in.
  final _live = BehaviorSubject<Map<String, SingleUseShell>>.seeded(const {});

  @override
  int get capacity => _config.resolve(_configKeys.inspectorHistory.global);

  @override
  List<String> newestKeys() => [
    for (final callId in _primary.transcript.toolCallIds(toolName: bashName))
      if (!_live.value.containsKey(callId))
        _layout.toolOutput(
          conversationId: conversation,
          agentId: primaryAgentSessionId,
          callId: callId,
        ),
  ];

  @override
  Future<RecordedShell?> load(String key) async =>
      switch (await _repository.recordedShellFor(
        key,
        scrollbackBytes: _configKeys.scrollbackBytes(_config),
      )) {
        ReplayReady(:final shell) => shell,
        NoReplay() => null,
      };

  @override
  void release(RecordedShell value) => unawaited(value.dispose());

  /// Remembers that [invocation] is running in [session], and takes what it
  /// leaves on its terminal the moment it settles.
  void attach(ToolCallInvocation invocation, SingleUseShell session) {
    final callId = invocation.callId;
    _live.add({..._live.value, callId: session});
    unawaited(session.ended.then((end) => _settle(invocation, end)));
  }

  /// Holds the replay before the live shell is let go of, so a watcher moving
  /// from one to the other finds it warm and never sees a gap.
  void _settle(ToolCallInvocation invocation, SingleUseShellEnd end) {
    if (disposed) return;
    final replay = end.replay;
    if (replay != null) {
      if (invocation.conversationId == conversation) {
        hold(invocation.outputPath, replay);
      } else {
        unawaited(replay.dispose());
      }
    }
    _live.add({..._live.value}..remove(invocation.callId));
  }

  /// What the call [callId] of [agentId] has to show of its shell as it runs,
  /// ends, and is read back.
  Stream<ShellCallAttachment> watch(
    String callId, {
    required String agentId,
  }) => _live
      .map((shells) => shells[callId])
      .distinct(identical)
      .switchMap((session) => _attachmentsFor(callId, agentId, session));

  Stream<ShellCallAttachment> _attachmentsFor(
    String callId,
    String agentId,
    SingleUseShell? session,
  ) async* {
    if (session != null) {
      yield ShellCallLive(session);
      return;
    }
    final path = _layout.toolOutput(
      conversationId: conversation,
      agentId: agentId,
      callId: callId,
    );
    final warm = take(path);
    if (warm != null) {
      yield ShellCallReplay(warm);
      return;
    }
    final bytes = await _repository.historyExtent(path);
    if (bytes == null) {
      yield const ShellCallNone();
      return;
    }
    // The chrome goes up before the parse, which runs off the main isolate
    // and lands warm whether or not the watcher is still there.
    yield ShellCallReading(bytes: bytes);
    yield* fetch(path).then(_attachmentOf).asStream();
  }

  static ShellCallAttachment _attachmentOf(RecordedShell? shell) =>
      shell == null ? const ShellCallNone() : ShellCallReplay(shell);

  @override
  Future<void> dispose() async {
    await super.dispose();
    await _live.close();
  }
}
