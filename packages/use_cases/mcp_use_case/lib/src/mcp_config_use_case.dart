import 'dart:async';

import 'package:config_repository/config_repository.dart';
import 'package:intentions/intentions.dart';
import 'package:mcp_repository/mcp_repository.dart';
import 'package:mcp_use_case/src/mcp_config_keys.dart';

@model
sealed class McpStatus {
  const McpStatus();
  String get description;
}

@model
final class McpAdmitted extends McpStatus {
  const McpAdmitted(this.count);
  final int count;
  @override
  String get description => 'Active · $count ${count == 1 ? 'tool' : 'tools'}';
}

@model
sealed class _Resolution {}

@model
final class _Ready implements _Resolution {
  const _Ready(this.server);
  final McpServer server;
}

@model
final class McpRejected extends McpStatus implements _Resolution {
  const McpRejected(this.description);
  @override
  final String description;
}

@model
final class McpLaunch {
  McpLaunch(List<McpServer> servers, Map<String, McpRejected> failures)
    : servers = List.unmodifiable(servers),
      failures = Map.unmodifiable(failures);
  final List<McpServer> servers;
  final Map<String, McpRejected> failures;
}

@useCase
class McpConfigUseCase implements ConfigCollectionEditor {
  McpConfigUseCase(this._config, this._keys)
    : _initial = _config.readMap(_keys.servers) {
    _refresh(_initial);
    _subscription = _config.watchMap(_keys.servers).listen(_refresh);
  }

  final ConfigRepository _config;
  final McpConfigKeys _keys;
  final ConfigMap _initial;
  late final StreamSubscription<ConfigMap> _subscription;
  final _updates = StreamController<ConfigCollectionRoster>.broadcast();
  Map<String, McpStatus> _status = const {};
  late _Roster _roster;
  static final _variable = RegExp(r'^[A-Za-z_][A-Za-z0-9_]*$');
  static final _id = RegExp(r'^[a-zA-Z0-9_.-]+$');

  @override
  String get collectionId => _keys.servers.key.id;
  @override
  ConfigCollectionRoster get roster => _roster;
  @override
  Stream<ConfigCollectionRoster> get rosterStream => _updates.stream;

  Future<void> dispose() async {
    await _subscription.cancel();
    await _updates.close();
  }

  void recordStartup(Map<String, McpStatus> report) {
    _status = Map.unmodifiable(report);
    _refresh(_config.readMap(_keys.servers));
  }

  void _refresh(ConfigMap saved) {
    _roster = _Roster([
      for (final id in {...saved.keys, ..._initial.keys}) _entry(id, saved),
    ]);
    _updates.add(_roster);
  }

  _Entry _entry(String id, ConfigMap saved) {
    final current = saved[id];
    final changed = !configValuesEqual(current, _initial[id]);
    final kind = current is ConfigMap
        ? _keys.transport.decode(current['transport']) as McpKind?
        : null;
    final enabled = current is ConfigMap && current['enabled'] == true;
    return _Entry(
      id,
      [
        if (changed) 'Restart required',
        if (current == null)
          'Deleted'
        else if (kind == null)
          'Invalid definition'
        else
          '${kind.label} · ${enabled ? 'Enabled' : 'Disabled'}',
        if (_status[id] case final status?) status.description,
      ].join(' · '),
      editable: current != null,
    );
  }

  @override
  ConfigEntryDraft createDraft({String? presetId}) => ConfigEntryDraft();

  @override
  ConfigEntryDraft? loadDraft(String id) {
    final raw = _config.readMap(_keys.servers)[id];
    if (raw == null) return null;
    return _draft(id, raw is ConfigMap ? raw : const {});
  }

  ConfigEntryDraft _draft(String id, ConfigMap raw) {
    var draft = ConfigEntryDraft(id: id);
    if (_keys.transport.decode(raw['transport']) case final McpKind kind) {
      draft = draft.withValue(_keys.transport, kind);
    }
    for (final key in _keys.section.activeFields(draft)) {
      final value = key.decode(raw[key.path.single]);
      if (value != null) draft = draft.withValue(key, value);
    }
    return draft;
  }

  @override
  ConfigSaveResult saveDraft(ConfigEntryDraft draft) {
    final saved = _config.readMap(_keys.servers);
    final id = draft.id ?? draft.read(_keys.name).trim();
    if (draft.id != null && !saved.containsKey(id)) {
      return const ConfigEntryMissing();
    }
    if (draft.id == null && saved.containsKey(id)) {
      return const ConfigEntryInvalid('Server name already exists.');
    }
    final data = <String, Object?>{
      for (final key in _keys.section.activeFields(draft))
        if (key != _keys.name) key.path.single: key.encode(draft.value(key)),
    };
    if (_resolve(id, data, null) case McpRejected(:final description)) {
      return ConfigEntryInvalid(description);
    }
    final result = _config.commit({
      _keys.servers.entry(id): SetConfigValue(data),
    });
    if (result is ConfigCommitFailed) {
      return ConfigEntryWriteFailed(result.message);
    }
    return ConfigEntrySaved(id);
  }

  @override
  ConfigDeleteResult deleteEntry(String id) {
    if (!_config.readMap(_keys.servers).containsKey(id)) {
      return const ConfigEntryMissing();
    }
    final result = _config.commit({
      _keys.servers.entry(id): const ConfigEditBase.clear(),
    });
    if (result is ConfigCommitFailed) {
      return ConfigEntryWriteFailed(result.message);
    }
    return const ConfigEntryDeleted();
  }

  McpLaunch launch(Map<String, String> environment) {
    final servers = <McpServer>[];
    final failures = <String, McpRejected>{};
    for (final entry in _initial.entries) {
      final raw = entry.value;
      if (raw is ConfigMap && raw['enabled'] == false) continue;
      switch (_resolve(entry.key, raw, environment)) {
        case final McpRejected failure:
          failures[entry.key] = failure;
        case _Ready(:final server):
          servers.add(server);
      }
    }
    return McpLaunch(servers, failures);
  }

  _Resolution _resolve(
    String id,
    Object? raw,
    Map<String, String>? environment,
  ) {
    if (!_id.hasMatch(id)) {
      return const McpRejected(
        'Use letters, digits, dots, _ or - in the server name.',
      );
    }
    if (raw is! ConfigMap ||
        raw['enabled'] is! bool ||
        _keys.transport.decode(raw['transport']) == null) {
      return const McpRejected('Invalid MCP definition.');
    }
    final draft = _draft(id, raw);
    for (final key in _keys.section.activeFields(draft)) {
      final field = key.path.single;
      if (raw.containsKey(field) && key.decode(raw[field]) == null) {
        return McpRejected('Invalid $field.');
      }
    }
    final kind = draft.read(_keys.transport);
    final refs = draft.read(switch (kind) {
      McpKind.stdio => _keys.env,
      McpKind.http => _keys.httpHeaders,
      McpKind.sse => _keys.sseHeaders,
    });
    final values = <String, String>{};
    for (final pair in refs.entries) {
      final ref = pair.value;
      if (ref is! String || !_variable.hasMatch(ref)) {
        return const McpRejected('Expected KEY=VARIABLE_NAME.');
      }
      final value = environment == null ? ref : environment[ref];
      if (value == null || value.isEmpty) {
        return McpRejected('Missing variable $ref.');
      }
      values[pair.key] = value;
    }
    final server = McpServer(id, switch (kind) {
      McpKind.stdio => McpStdio(
        command: draft.read(_keys.command),
        args: draft.read(_keys.args),
        environment: values,
      ),
      McpKind.http => McpHttp(draft.read(_keys.httpUrl), values),
      McpKind.sse => McpSse(draft.read(_keys.sseUrl), values),
    });
    if (!server.valid) {
      return McpRejected(
        kind == McpKind.stdio
            ? 'Check the executable, arguments and environment.'
            : 'Check URL and headers. Remote credentials require HTTPS.',
      );
    }
    return _Ready(server);
  }
}

@model
final class _Roster implements ConfigCollectionRoster {
  _Roster(List<_Entry> entries) : entries = List.unmodifiable(entries);
  @override
  final List<_Entry> entries;
  @override
  ConfigCollectionEntry? entry(String id) =>
      entries.where((e) => e.id == id).firstOrNull;
  @override
  String? deletionWarning(String id) =>
      'Running tools stay available until restart.';
}

@model
final class _Entry implements ConfigCollectionEntry {
  const _Entry(this.id, this.subtitle, {required this.editable});
  @override
  final String id;
  @override
  String get displayName => id;
  @override
  final String subtitle;
  @override
  final bool editable;
  @override
  ConfigEntryCommand? get command => null;
}
