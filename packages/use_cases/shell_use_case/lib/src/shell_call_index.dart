import 'dart:async';

import 'package:config_repository/config_repository.dart';
import 'package:conversation_cache/conversation_cache.dart';
import 'package:conversation_protocol/conversation_protocol.dart';
import 'package:intentions/intentions.dart';
import 'package:rxdart/rxdart.dart';
import 'package:shell_repository/shell_repository.dart';
import 'package:shell_use_case/src/shell_call_attachment.dart';
import 'package:shell_use_case/src/shell_config_keys.dart';
import 'package:shell_use_case/src/shell_tools.dart';
import 'package:shell_use_case/src/shell_use_case.dart';
import 'package:tool_protocol/tool_protocol.dart';

/// Live shells and selected recordings for one open session.
@PartOf(ShellUseCase)
final class ShellCallIndex
    extends ConversationCache<ToolOutput, RecordedShell> {
  ShellCallIndex({
    required ShellRepository repository,
    required ToolOutputAccess outputs,
    required ConversationLayout layout,
    required ConfigKeyResolver config,
    required ShellConfigKeys configKeys,
  }) : _repository = repository,
       _outputs = outputs,
       _layout = layout,
       _config = config,
       _configKeys = configKeys;

  final ShellRepository _repository;
  final ToolOutputAccess _outputs;
  final ConversationLayout _layout;
  final ConfigKeyResolver _config;
  final ShellConfigKeys _configKeys;

  final _live = BehaviorSubject<Map<ToolCallIdentity, SingleUseShell>>.seeded(
    const {},
  );

  @override
  int get capacity => _config.resolve(_configKeys.inspectorHistory.global);

  @override
  Iterable<ToolOutput> newestKeys() => _outputs.newest.where(
    (key) => key.toolName == bashName && key.readableBytes != null,
  );

  @override
  bool authorized(ToolOutput key) =>
      key.toolName == bashName &&
      key.readableBytes != null &&
      _outputs.lookup(key.identity.agentId, key.identity.callId) == key;

  @override
  Future<RecordedShell?> load(ToolOutput key) async =>
      switch (await _repository.recordedShellFor(
        _layout.toolOutput(key.identity),
        readableBytes: key.readableBytes,
        scrollbackBytes: _configKeys.scrollbackBytes(_config),
      )) {
        ReplayReady(:final shell) => shell,
        NoReplay() => null,
      };

  @override
  void release(RecordedShell value) => unawaited(value.dispose());

  void attach(ToolCallInvocation invocation, SingleUseShell session) {
    final identity = invocation.identity;
    _live.add({..._live.value, identity: session});
    unawaited(session.ended.then((end) => _settle(identity, end)));
  }

  Future<void> _settle(ToolCallIdentity identity, SingleUseShellEnd end) async {
    if (end.replay case final replay?) {
      final key = _outputs.lookup(identity.agentId, identity.callId);
      if (key == null ||
          key.identity != identity ||
          !current(key) ||
          await _repository.historyExtent(_layout.toolOutput(identity)) !=
              key.readableBytes) {
        release(replay);
      } else {
        hold(key, replay);
      }
    }
    if (!disposed) _live.add({..._live.value}..remove(identity));
  }

  bool active(ToolCallIdentity identity) =>
      !disposed && _live.value.containsKey(identity);

  Stream<ShellCallAttachment> watch(
    String callId, {
    required String agentId,
  }) => Rx.combineLatest2(
    _outputs.watch(agentId, callId),
    _live,
    (_, shells) {
      final key = _outputs.lookup(agentId, callId);
      if (key == null ||
          key.toolName != bashName ||
          key.readableBytes == null && !shells.containsKey(key.identity)) {
        return null;
      }
      return key;
    },
  ).distinct().switchMap(_attachments);

  Stream<ShellCallAttachment> _attachments(ToolOutput? key) async* {
    if (key == null) {
      yield const ShellCallNone();
      return;
    }
    final id = key.identity;
    if (key.readableBytes == null &&
        active(id) &&
        _outputs.lookup(id.agentId, id.callId) == key) {
      yield ShellCallLive(_live.value[id]!);
      return;
    }
    if (!current(key)) {
      yield const ShellCallNone();
      return;
    }
    final warm = take(key);
    if (warm != null) {
      yield ShellCallReplay(warm);
      return;
    }

    yield ShellCallReading(bytes: key.readableBytes!);
    yield* fetch(key).asStream().map(
      (replay) => replay == null || !current(key)
          ? const ShellCallNone()
          : ShellCallReplay(replay),
    );
  }

  @override
  Future<void> dispose() async {
    await super.dispose();
    await _live.close();
  }
}
