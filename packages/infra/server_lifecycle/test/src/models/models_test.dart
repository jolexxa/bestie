import 'dart:convert';

import 'package:server_lifecycle/server_lifecycle.dart';
import 'package:test/test.dart';

Map<String, Object?> _wire(String json) =>
    jsonDecode(json) as Map<String, Object?>;

void main() {
  group('HealthResponse', () {
    test('round-trips in snake case', () {
      const health = HealthResponse(
        protocolVersion: 1,
        serverVersion: '0.1.0',
        pid: 42,
      );

      expect(_wire(health.toJson()), {
        'protocol_version': 1,
        'server_version': '0.1.0',
        'pid': 42,
      });
      expect(HealthResponseMapper.fromJson(health.toJson()), health);
    });
  });

  group('ServerStopReason', () {
    test('is spelled in snake case on the wire', () {
      expect(ServerStopReason.idle.toValue(), 'idle');
      expect(
        ServerStopReasonMapper.fromValue('unclaimed'),
        ServerStopReason.unclaimed,
      );
    });

    test('keeps the wire name a lost dependency has always had', () {
      expect(ServerStopReason.dependencyLost.toValue(), 'engine_lost');
      expect(
        ServerStopReasonMapper.fromValue('engine_lost'),
        ServerStopReason.dependencyLost,
      );
    });
  });

  group('ServerExitCode', () {
    test('names every code any server ends with', () {
      expect(
        {for (final exit in ServerExitCode.values) exit.code: exit},
        {
          0: ServerExitCode.stopped,
          69: ServerExitCode.bindFailed,
          73: ServerExitCode.lockFailed,
          75: ServerExitCode.alreadyRunning,
        },
      );
    });

    test('finds an exit by its code', () {
      expect(ServerExitCode.of(73), ServerExitCode.lockFailed);
      expect(ServerExitCode.of(1), isNull);
    });
  });

  group('ServerLockFile', () {
    test('round-trips under its default file name', () {
      const lock = ServerLockFile(pid: 42, port: 52100, protocolVersion: 1);

      expect(ServerLockFile.fileName, 'server.lock');
      expect(_wire(lock.toJson()), {
        'pid': 42,
        'port': 52100,
        'protocol_version': 1,
      });
      expect(ServerLockFileMapper.fromJson(lock.toJson()), lock);
    });
  });
}
