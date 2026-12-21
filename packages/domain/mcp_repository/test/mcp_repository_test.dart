import 'dart:async';

import 'package:mcp_client/mcp_client.dart';
import 'package:mcp_repository/mcp_repository.dart';
import 'package:mocktail/mocktail.dart';
import 'package:test/test.dart';

class _Client extends Mock implements BestieMcpClient {}

void main() {
  test('routes only the exposed names for this server and session', () async {
    final client = _Client();
    final repo = McpRepository('my.notes', client);
    const args = {'to': 'Review'};

    when(client.discover).thenAnswer(
      (_) async => const McpDiscovered([
        McpTool(
          'rename.note',
          'Rename',
          {'type': 'object'},
          meta: {'custom': 1},
        ),
      ]),
    );
    when(
      () => client.invoke('rename.note', args),
    ).thenReturn(McpInvocation(Future.value(const McpSucceeded('ok')), () {}));
    when(client.close).thenAnswer((_) async {});
    expect(await repo.connect(), isA<McpConnected>());
    expect(await repo.connect(), isA<McpConnected>());
    verify(client.discover).called(1);
    final name = repo.tools.keys.single;
    expect(repo.tools[name]!.meta, {'custom': 1});
    expect(name, 'mcp__my_notes__rename_note');
    expect(await repo.invoke(name, args).result, isA<McpSucceeded>());
    await repo.dispose();
    final stale = repo.invoke(name, args)..cancel();
    expect(await stale.result, isA<McpFailed>());
    verify(() => client.invoke('rename.note', args)).called(1);
  });

  for (final disconnect in [true, false]) {
    final action = disconnect ? 'disposal' : 'startup cancellation';
    test('ignores discovery that finishes after $action', () async {
      final client = _Client();
      final repo = McpRepository('notes', client);
      final discovery = Completer<McpDiscovery>();
      final cancelled = Completer<void>();
      when(client.discover).thenAnswer((_) => discovery.future);
      when(client.close).thenAnswer((_) async {});
      final connection = repo.connect(cancelled: cancelled.future);
      if (disconnect) {
        await repo.dispose();
      } else {
        cancelled.complete();
      }
      expect(await connection, isA<McpConnectionCancelled>());
      discovery.complete(
        const McpDiscovered([McpTool('rename', 'Rename', {})]),
      );
      await discovery.future;
      expect(await repo.connect(), isA<McpConnectionCancelled>());
      expect(repo.tools, isEmpty);
      await repo.dispose();
      verify(client.close).called(1);
      verify(client.discover).called(1);
    });
  }

  test('rejects tools that collide at the provider name limit', () async {
    final client = _Client();
    final prefix = 'x' * 64;
    when(client.discover).thenAnswer(
      (_) async => McpDiscovered([
        McpTool('${prefix}a', 'a', const {}),
        McpTool('${prefix}b', 'b', const {}),
      ]),
    );
    final repo = McpRepository('notes', client);
    expect(await repo.connect(), isA<McpConnectionFailed>());
    expect(repo.tools, isEmpty);
  });

  test('rejects collisions after normalizing tool names', () async {
    final client = _Client();
    when(client.discover).thenAnswer(
      (_) async => const McpDiscovered([
        McpTool('a.b', 'a', {}),
        McpTool('a_b', 'b', {}),
      ]),
    );
    expect(
      await McpRepository('notes', client).connect(),
      isA<McpConnectionFailed>(),
    );
  });
}
