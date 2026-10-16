import 'dart:async';

import 'package:agent_repository/agent_repository.dart';
import 'package:bestie_shell_use_case/src/shell_call_attachment.dart';
import 'package:bestie_shell_use_case/src/shell_config_keys.dart';
import 'package:bestie_shell_use_case/src/shell_tools.dart';
import 'package:bestie_shell_use_case/src/shell_use_case.dart';
import 'package:config_repository/config_repository.dart';
import 'package:conversation_layout/conversation_layout.dart';
import 'package:intentions/intentions.dart';
import 'package:lru_cache/lru_cache.dart';
import 'package:rxdart/rxdart.dart';
import 'package:shell_repository/shell_repository.dart';
import 'package:tool_protocol/tool_protocol.dart';

/// Maps each agent shell to the tool call that ran it, and keeps what the
/// newest settled calls left on their terminals warm for as long as the
/// primary stays in its conversation.
@PartOf(ShellUseCase)
final class ShellCallIndex {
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
       _conversation = primary.transcript.conversationId {
    _conversations = primary.stream
        .map((_) => primary.transcript.conversationId)
        .distinct()
        .listen(_enterConversation);
    unawaited(_prewarm(_conversation));
  }

  final ShellRepository _repository;
  final AgentSession _primary;
  final ConversationLayout _layout;
  final ConfigKeyResolver _config;
  final ShellConfigKeys _configKeys;

  /// The live shell each unfinished call runs in.
  final _live = BehaviorSubject<Map<String, SingleUseShell>>.seeded(const {});

  /// Settled calls on their terminals by record path, most recently looked
  /// at last.
  late final LruCache<String, RecordedShell> _warm = LruCache(
    capacity: _history,
    release: (shell) => unawaited(shell.dispose()),
  );

  /// Reads in flight by record path, shared by everyone asking for one.
  final Map<String, Future<ReplayResult>> _parsing = {};

  /// The conversation whose calls are addressable.
  String _conversation;

  late final StreamSubscription<String> _conversations;

  bool _disposed = false;

  /// How many settled calls to keep warm.
  int get _history => _config.resolve(_configKeys.inspectorHistory.global);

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
    if (_disposed) return;
    final replay = end.replay;
    if (replay != null) {
      if (invocation.conversationId == _conversation) {
        _hold(invocation.outputPath, replay);
      } else {
        unawaited(replay.dispose());
      }
    }
    _live.add({..._live.value}..remove(invocation.callId));
  }

  void _hold(String path, RecordedShell shell) => _warm
    ..capacity = _history
    ..put(path, shell);

  /// Makes [id]'s calls the addressable ones, letting the last conversation's
  /// replays go and warming as many of this one's newest as are kept.
  void _enterConversation(String id) {
    if (_conversation == id) return;
    _conversation = id;
    _warm
      ..clear()
      ..capacity = _history;
    unawaited(_prewarm(id));
  }

  /// Parses the newest records oldest first, so the newest ends up the most
  /// recently used.
  Future<void> _prewarm(String conversation) async {
    final newest = [
      for (final callId in _primary.transcript.toolCallIds(toolName: bashName))
        if (!_live.value.containsKey(callId)) callId,
    ].take(_warm.capacity).toList();
    for (final callId in newest.reversed) {
      if (_disposed || conversation != _conversation) return;
      await _parse(
        _layout.toolOutput(
          conversationId: conversation,
          agentId: primaryAgentSessionId,
          callId: callId,
        ),
      );
    }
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
      conversationId: _conversation,
      agentId: agentId,
      callId: callId,
    );
    final warm = _warm.take(path);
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
    yield* _parse(path).then(_attachmentOf).asStream();
  }

  static ShellCallAttachment _attachmentOf(ReplayResult result) =>
      switch (result) {
        ReplayReady(:final shell) => ShellCallReplay(shell),
        NoReplay() => const ShellCallNone(),
      };

  /// Reads and parses the record at [path], once however many ask.
  Future<ReplayResult> _parse(String path) =>
      _parsing.putIfAbsent(path, () => _read(path));

  Future<ReplayResult> _read(String path) async {
    final result = await _repository.recordedShellFor(
      path,
      scrollbackBytes: _configKeys.scrollbackBytes(_config),
    );
    unawaited(_parsing.remove(path));
    if (result is! ReplayReady) return result;
    if (_disposed) {
      unawaited(result.shell.dispose());
    } else {
      _hold(path, result.shell);
    }
    return result;
  }

  Future<void> dispose() async {
    _disposed = true;
    await _conversations.cancel();
    _warm.clear();
    await _live.close();
  }
}
