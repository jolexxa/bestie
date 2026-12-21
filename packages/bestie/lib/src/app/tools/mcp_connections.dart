import 'dart:async';

import 'package:bestie/src/app/tools/session_tools.dart';
import 'package:intentions/intentions.dart';
import 'package:mcp_repository/mcp_repository.dart';
import 'package:mcp_use_case/mcp_use_case.dart';

@model
enum McpStartupMode { strict, interactive }

@model
sealed class McpStartup {
  const McpStartup();
}

@model
final class McpStarted extends McpStartup {
  McpStarted(this.tools, Map<String, McpStatus> status)
    : status = Map.unmodifiable(status);
  final SessionTools tools;
  final Map<String, McpStatus> status;
}

@model
final class McpStartupFailed extends McpStartup {
  const McpStartupFailed(this.reason);
  final String reason;
}

@model
final class McpStartupCancelled extends McpStartup {
  const McpStartupCancelled();
}

/// The first server to claim a tool name wins.
@model
final class McpConnections {
  McpConnections(this._create);
  final McpRepository Function(McpServer) _create;
  final _admitted = <McpRepository>[];
  final _stop = Completer<void>();
  bool get cancelled => _stop.isCompleted;
  void _cancel() {
    if (!cancelled) _stop.complete();
  }

  Future<McpStartup> open(
    McpLaunch launch, {
    required McpStartupMode mode,
    Future<void>? cancelled,
  }) async {
    if (cancelled != null) {
      unawaited(cancelled.then((_) => _cancel()));
      await Future<void>.value();
    }
    final report = <String, McpStatus>{...launch.failures};
    if (this.cancelled) return const McpStartupCancelled();
    if (mode == McpStartupMode.strict && launch.failures.isNotEmpty) {
      final failure = launch.failures.entries.first;
      return McpStartupFailed('${failure.key}: ${failure.value.description}');
    }
    final responders = <McpUseCase>[];
    var tools = SessionTools(responders);
    for (final server in launch.servers) {
      if (this.cancelled) return const McpStartupCancelled();
      McpRepository? repository;
      late final String failure;
      try {
        repository = _create(server);
        switch (await repository.connect(cancelled: _stop.future)) {
          case McpConnectionCancelled():
            return const McpStartupCancelled();
          case McpConnectionFailed(:final reason):
            failure = reason;
          case McpConnected():
            final responder = McpUseCase(repository);
            final candidate = SessionTools([...responders, responder]);
            if (candidate.conflict case final issue?) {
              failure = issue.reason;
              break;
            }
            final count = responder.definitions.definitions.length;
            if (this.cancelled) return const McpStartupCancelled();
            tools = candidate;
            responders.add(responder);
            report[server.name] = McpAdmitted(count);
            _admitted.add(repository);
            repository = null;
            continue;
        }
      } on Object {
        failure = 'Could not open MCP server.';
      } finally {
        if (repository != null) await _close(repository);
      }
      if (this.cancelled) return const McpStartupCancelled();
      if (mode == McpStartupMode.strict) {
        return McpStartupFailed('${server.name}: $failure');
      }
      report[server.name] = McpRejected(failure);
    }
    if (this.cancelled) return const McpStartupCancelled();
    return McpStarted(tools, report);
  }

  Future<void> _close(McpRepository repository) async {
    try {
      await repository.dispose();
    } on Object {
      // A failed close must not prevent other sessions from being released.
    }
  }

  Future<void> dispose() async {
    _cancel();
    final pending = _admitted.reversed.toList();
    _admitted.clear();
    for (final repository in pending) {
      await _close(repository);
    }
  }
}
