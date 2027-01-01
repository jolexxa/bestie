import 'dart:async';

import 'package:config_repository/config_repository.dart';
import 'package:conversation_cache/conversation_cache.dart';
import 'package:conversation_protocol/conversation_protocol.dart';
import 'package:intentions/intentions.dart';
import 'package:rxdart/rxdart.dart';
import 'package:shell_repository/shell_repository.dart';
import 'package:shell_use_case/src/shell_call_attachment.dart';
import 'package:shell_use_case/src/shell_config_keys.dart';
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

  ToolOutput? _readable(
    String agentId,
    String callId, {
    ToolCallIdentity? reader,
  }) {
    if (disposed) return null;
    final key = _outputs.lookup(
      agentId,
      callId,
      kind: ToolOutputKind.shell,
      reader: reader,
    );
    if (key == null || key.readableBytes != null) return key;
    return _live.value.containsKey(key.identity) ? key : null;
  }

  Future<ShellHistoryPage?> read(
    ToolCallInvocation invocation,
    String callId,
    ToolDispatch dispatch, {
    required int at,
  }) async {
    final reader = invocation.identity;
    await dispatch.resumed;
    if (!dispatch.current) return null;
    final key = _readable(reader.agentId, callId, reader: reader);
    if (key == null) return null;
    final page = await _repository.readHistory(
      _layout.toolOutput(key.identity),
      readableBytes: key.readableBytes,
      length: invocation.maxOutputChars,
      at: at,
    );
    await dispatch.resumed;
    if (!dispatch.current) return null;
    return _readable(reader.agentId, callId, reader: reader) == key
        ? page
        : null;
  }

  @override
  Iterable<ToolOutput> newestKeys() => _outputs.newest.where(
    (key) => key.kind == ToolOutputKind.shell && key.readableBytes != null,
  );

  @override
  bool authorized(ToolOutput key) =>
      key.readableBytes != null &&
      _readable(key.identity.agentId, key.identity.callId) == key;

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
      final key = _readable(identity.agentId, identity.callId);
      if (key == null ||
          key.identity != identity ||
          key.readableBytes == null ||
          await _repository.historyExtent(_layout.toolOutput(identity)) !=
              key.readableBytes) {
        release(replay);
      } else {
        hold(key, replay);
      }
    }
    if (!disposed) _live.add({..._live.value}..remove(identity));
  }

  Stream<ShellCallAttachment> watch(
    String callId, {
    required String agentId,
  }) => Rx.combineLatest2(
    _outputs.watch(agentId, callId),
    _live,
    (_, _) => _readable(agentId, callId),
  ).distinct().switchMap(_attachments);

  Stream<ShellCallAttachment> _attachments(ToolOutput? key) async* {
    if (key == null ||
        _readable(key.identity.agentId, key.identity.callId) != key) {
      yield const ShellCallNone();
      return;
    }
    if (key.readableBytes == null) {
      yield ShellCallLive(_live.value[key.identity]!);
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
