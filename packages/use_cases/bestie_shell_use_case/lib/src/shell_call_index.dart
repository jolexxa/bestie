import 'dart:async';

import 'package:agent_repository/agent_repository.dart';
import 'package:bestie_shell_use_case/src/agent_shell_attachment.dart';
import 'package:bestie_shell_use_case/src/shell_tools.dart';
import 'package:bestie_shell_use_case/src/shell_use_case.dart';
import 'package:intentions/intentions.dart';
import 'package:lru_cache/lru_cache.dart';
import 'package:rxdart/rxdart.dart';
import 'package:shell_repository/shell_repository.dart';
import 'package:tool_protocol/tool_protocol.dart';

/// Maps each agent shell to the tool call that ran it, and keeps what the
/// newest settled calls left on their terminals warm.
@PartOf(ShellUseCase)
final class ShellCallIndex {
  ShellCallIndex({
    required ShellRepository repository,
    required AgentRepository agents,
    required int Function() history,
    required int Function() scrollbackBytes,
  }) : _repository = repository,
       _agents = agents,
       _history = history,
       _scrollbackBytes = scrollbackBytes;

  final ShellRepository _repository;
  final AgentRepository _agents;

  /// How many settled calls to keep warm.
  final int Function() _history;

  /// Scrollback a replay is parsed with.
  final int Function() _scrollbackBytes;

  /// The live shell each unfinished call runs in.
  final _live = BehaviorSubject<Map<String, SingleUseShell>>.seeded(const {});

  /// Settled calls on their terminals, most recently looked at last.
  late final LruCache<String, RecordedShell> _shellCache = LruCache(
    capacity: _history(),
    release: (shell) => unawaited(shell.dispose()),
  );

  /// Reads in flight, shared by everyone asking for the same call.
  final Map<String, Future<ReplayResult>> _parsing = {};

  /// How many are watching each call, which is what pins its replay.
  final Map<String, int> _watchers = {};

  /// Bumped each time the conversation changes, so a parse begun for the one
  /// before lands nowhere.
  int _generation = 0;

  /// The conversation whose calls are addressable.
  String? _conversation;

  bool _disposed = false;

  /// Remembers that [invocation] is running in [session], and takes what it
  /// leaves on its terminal the moment it settles.
  void attach(ToolCallInvocation invocation, SingleUseShell session) {
    final callId = invocation.callId;
    _live.add({..._live.value, callId: session});
    unawaited(
      session.ended.then(
        (end) => _settle(callId, invocation.conversationId, end),
      ),
    );
  }

  /// Holds the replay before the live shell is let go of, so a watcher moving
  /// from one to the other finds it warm and never sees a gap.
  void _settle(String callId, String conversationId, SingleUseShellEnd end) {
    if (_disposed) return;
    final replay = end.replay;
    if (replay != null) {
      if (conversationId == _conversation) {
        _hold(callId, replay);
      } else {
        unawaited(replay.dispose());
      }
    }
    _live.add({..._live.value}..remove(callId));
  }

  void _hold(String callId, RecordedShell shell) {
    final pinned =
        !_shellCache.contains(callId) && _watchers.containsKey(callId);
    _shellCache
      ..capacity = _history()
      ..put(callId, shell, pinned: pinned);
  }

  /// Makes [id]'s calls the addressable ones, letting the last conversation's
  /// replays go and warming as many of this one's newest as are kept.
  Future<void> enterConversation(String id) async {
    if (_conversation == id) return;
    _conversation = id;
    _generation += 1;
    _shellCache
      ..clear()
      ..capacity = _history();
    await _prewarm(id, _generation);
  }

  /// Parses the newest records oldest first, so the newest ends up the most
  /// recently used.
  Future<void> _prewarm(String conversation, int generation) async {
    final newest = [
      for (final callId in _agents.primaryToolCallIds(toolName: bashName))
        if (!_live.value.containsKey(callId)) callId,
    ].take(_shellCache.capacity).toList();
    for (final callId in newest.reversed) {
      if (_disposed || generation != _generation) return;
      await _parse(
        callId,
        _agents.toolOutputPath(
          conversationId: conversation,
          agentId: primaryAgentSessionId,
          callId: callId,
        ),
        generation,
      );
    }
  }

  /// What the call [callId] of [agentId] has to show of its shell as it runs,
  /// ends, and is read back.
  Stream<AgentShellAttachment> watch(
    String callId, {
    required String agentId,
  }) => _live
      .map((shells) => shells[callId])
      .distinct(identical)
      .switchMap((session) => _attachmentsFor(callId, agentId, session))
      .doOnListen(() => _watched(callId))
      .doOnCancel(() => _unwatched(callId));

  void _watched(String callId) {
    final count = (_watchers[callId] ?? 0) + 1;
    _watchers[callId] = count;
    if (count == 1) _shellCache.pin(callId);
  }

  void _unwatched(String callId) {
    final count = (_watchers[callId] ?? 1) - 1;
    if (count > 0) {
      _watchers[callId] = count;
      return;
    }
    _watchers.remove(callId);
    _shellCache.unpin(callId);
  }

  Stream<AgentShellAttachment> _attachmentsFor(
    String callId,
    String agentId,
    SingleUseShell? session,
  ) async* {
    if (session != null) {
      yield AgentShellLive(session);
      return;
    }
    final warm = _shellCache.take(callId);
    if (warm != null) {
      yield AgentShellReplay(warm);
      return;
    }
    final conversation = _conversation;
    if (conversation == null) {
      yield const AgentShellNone();
      return;
    }
    final path = _agents.toolOutputPath(
      conversationId: conversation,
      agentId: agentId,
      callId: callId,
    );
    final bytes = await _repository.transcriptExtent(path);
    if (bytes == null) {
      yield const AgentShellNone();
      return;
    }
    // The chrome goes up before the parse, which runs off the main isolate.
    yield AgentShellLoading(bytes: bytes);
    final generation = _generation;
    final result = await _parse(callId, path, generation);
    yield switch (result) {
      ReplayReady(:final shell) when generation == _generation =>
        AgentShellReplay(shell),
      ReplayReady() || NoReplay() => const AgentShellNone(),
    };
  }

  /// Reads and parses the record at [path] for [callId], once however many
  /// ask.
  Future<ReplayResult> _parse(String callId, String path, int generation) =>
      _parsing.putIfAbsent(callId, () => _read(callId, path, generation));

  Future<ReplayResult> _read(
    String callId,
    String path,
    int generation,
  ) async {
    final result = await _repository.recordedShellFor(
      path,
      scrollbackBytes: _scrollbackBytes(),
    );
    unawaited(_parsing.remove(callId));
    if (result is! ReplayReady) return result;
    if (_disposed || generation != _generation) {
      unawaited(result.shell.dispose());
    } else {
      _hold(callId, result.shell);
    }
    return result;
  }

  Future<void> dispose() async {
    _disposed = true;
    _generation += 1;
    _shellCache.clear();
    _watchers.clear();
    await _live.close();
  }
}
