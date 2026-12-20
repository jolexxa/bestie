import 'package:mcp_client/mcp_client.dart';
import 'package:mcp_repository/mcp_repository.dart';
import 'package:mocktail/mocktail.dart';
import 'package:test/test.dart';

class _Client extends Mock implements McpStdioClient {}

void main() {
  test('routes only the exposed names for this server and session', () async {
    final client = _Client();
    final repo = McpRepository('my.notes', client);
    const args = {'to': 'Review'};
    final cancel = McpCancellation();
    when(client.discover).thenAnswer(
      (_) async => const McpDiscovered([
        McpTool('rename.note', 'Rename', {'type': 'object'}),
      ]),
    );
    when(
      () => client.invoke('rename.note', args, cancel),
    ).thenAnswer((_) async => const McpSucceeded('ok'));
    when(client.close).thenAnswer((_) async {});
    final connection = await repo.connect() as McpConnected;
    final name = connection.tools.keys.single;
    expect(name, 'mcp__my_notes__rename_note');
    expect(await repo.invoke(name, args, cancel), isA<McpSucceeded>());
    await repo.dispose();
    expect(await repo.invoke(name, args, cancel), isA<McpFailed>());
    verify(() => client.invoke('rename.note', args, cancel)).called(1);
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
