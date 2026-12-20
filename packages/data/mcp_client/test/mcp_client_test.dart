import 'package:mcp_client/mcp_client.dart';
import 'package:mcp_dart/mcp_dart.dart' as sdk;
import 'package:mocktail/mocktail.dart';
import 'package:test/test.dart';

class _Client extends Mock implements sdk.McpClient {}

class _Transport extends Mock implements sdk.Transport {}

void main() {
  late _Client wire;
  late _Transport transport;
  late McpStdioClient client;

  setUpAll(() {
    registerFallbackValue(const sdk.CallToolRequest(name: 'tool'));
    registerFallbackValue(const sdk.ListToolsRequest());
    registerFallbackValue(const sdk.RequestOptions());
  });
  setUp(() {
    wire = _Client();
    transport = _Transport();
    client = McpStdioClient(wire, transport);
    when(() => wire.connect(transport)).thenAnswer((_) async {});
    when(wire.getServerCapabilities).thenReturn(
      const sdk.ServerCapabilities(tools: sdk.ServerCapabilitiesTools()),
    );
    when(wire.close).thenAnswer((_) async {});
    when(transport.close).thenAnswer((_) async {});
  });

  test('negotiates before reading all pages and preserves schemas', () async {
    when(() => wire.listTools(params: any(named: 'params'))).thenAnswer((
      call,
    ) async {
      final page = call.namedArguments[#params] as sdk.ListToolsRequest;
      return sdk.ListToolsResult(
        tools: [
          sdk.Tool.fromJson({
            'name': page.cursor == null ? 'list_notes' : 'rename_note',
            'inputSchema': {
              'type': 'object',
              'properties': {
                'name': {'type': 'string'},
              },
            },
          }),
        ],
        nextCursor: page.cursor == null ? 'second' : null,
      );
    });
    final result = await client.discover() as McpDiscovered;
    expect(result.tools.map((tool) => tool.name), [
      'list_notes',
      'rename_note',
    ]);
    expect(result.tools.last.schema['properties'], contains('name'));
    verify(() => wire.connect(transport)).called(1);
  });

  test('rejects repeated cursors', () async {
    when(() => wire.listTools(params: any(named: 'params'))).thenAnswer(
      (_) async => const sdk.ListToolsResult(tools: [], nextCursor: 'same'),
    );
    expect(await client.discover(), isA<McpUnavailable>());
  });

  test(
    'passes arguments and abort signal through and surfaces tool errors',
    () async {
      late sdk.AbortSignal signal;
      when(
        () => wire.callTool(any(), options: any(named: 'options')),
      ).thenAnswer((call) async {
        final request = call.positionalArguments.first as sdk.CallToolRequest;
        expect(request.name, 'rename_note');
        expect(request.arguments, {'name': 'Review'});
        signal = (call.namedArguments[#options] as sdk.RequestOptions).signal!;
        return const sdk.CallToolResult(
          content: [sdk.TextContent(text: 'missing')],
          isError: true,
        );
      });
      final abort = McpCancellation();
      final result = await client.invoke('rename_note', {
        'name': 'Review',
      }, abort);
      expect((result as McpFailed).message, 'missing');
      abort.cancel();
      expect(signal.aborted, isTrue);
    },
  );

  test('a broken server is closed even when discovery fails', () async {
    when(() => wire.connect(transport)).thenThrow(const FormatException());
    expect(await client.discover(), isA<McpUnavailable>());
    await client.close();
    await client.close();
    verify(transport.close).called(1);
  });
}
