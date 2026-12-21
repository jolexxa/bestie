import 'package:mcp_client/mcp_client.dart';
import 'package:mcp_dart/mcp_dart.dart' as sdk;
import 'package:mocktail/mocktail.dart';
import 'package:test/test.dart';

class _Client extends Mock implements sdk.McpClient {}

class _Transport extends Mock implements sdk.Transport {}

void main() {
  late _Client wire;
  late _Transport transport;
  late BestieMcpClient client;

  setUpAll(() {
    registerFallbackValue(const sdk.CallToolRequest(name: 'tool'));
    registerFallbackValue(const sdk.ListToolsRequest());
    registerFallbackValue(const sdk.RequestOptions());
  });
  setUp(() {
    wire = _Client();
    transport = _Transport();
    client = BestieMcpClient(wire, transport);
    when(() => wire.connect(transport)).thenAnswer((_) async {});
    when(wire.getServerCapabilities).thenReturn(
      const sdk.ServerCapabilities(tools: sdk.ServerCapabilitiesTools()),
    );
    when(wire.close).thenAnswer((_) async {});
    when(transport.close).thenAnswer((_) async {});
  });

  test('validates local launches before starting any process', () async {
    final stdio = McpStdio(
      command: 'notes',
      args: ['list'],
      environment: {'MODE': 'read'},
    );
    final notes = McpServer('notes', stdio);
    expect(notes.valid, isTrue);
    expect(McpServer('two\nlines', stdio).valid, isFalse);
    expect(
      McpStdio(
        command: 'notes',
        args: ['bad\x00'],
        environment: const {},
      ).valid,
      isFalse,
    );
    expect(
      McpStdio(
        command: 'notes',
        args: const [],
        environment: const {'A=B': 'x'},
      ).valid,
      isFalse,
    );
    final local = BestieMcpClient.forServer(
      notes,
      cwd: '/',
      version: '1',
      environment: const {},
    );
    await local.close();
  });

  test('preserves non-text and structured results', () async {
    when(() => wire.callTool(any(), options: any(named: 'options'))).thenAnswer(
      (_) async => sdk.CallToolResult.fromJson({
        'content': [
          {'type': 'image', 'data': 'AQ==', 'mimeType': 'image/png'},
        ],
        'structuredContent': {'count': 1},
      }),
    );
    final result = await client.invoke('list', {}).result as McpSucceeded;
    expect(result.text, contains('image/png'));
    expect(result.text, endsWith('\n{"count":1}'));
  });

  test('lost stdio replies never confirm tool completion', () async {
    when(
      () => wire.callTool(any(), options: any(named: 'options')),
    ).thenThrow(StateError('private'));
    final result = await client.invoke('draw', {}).result as McpFailed;
    expect(result.confirmed, isFalse);
    expect(result.message, isNot(contains('private')));
  });

  test('negotiates before reading all pages and preserves schemas', () async {
    const meta = {
      'example.org/ui': {'visible': true},
    };
    when(() => wire.listTools(params: any(named: 'params'))).thenAnswer((
      call,
    ) async {
      final page = call.namedArguments[#params] as sdk.ListToolsRequest;
      return sdk.ListToolsResult(
        tools: [
          sdk.Tool.fromJson({
            'name': page.cursor == null ? 'list_notes' : 'rename_note',
            if (page.cursor != null) '_meta': meta,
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
    expect(result.tools.first.meta, isNull);
    expect(result.tools.last.meta, meta);
    expect(result.tools.last.schema, isNot(contains('_meta')));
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
      final call = client.invoke('rename_note', {'name': 'Review'});
      final result = await call.result;
      expect((result as McpFailed).message, 'missing');
      call.cancel();
      expect(signal.aborted, isTrue);
    },
  );

  test('a dropped child response cannot confirm release', () async {
    when(
      () => wire.callTool(any(), options: any(named: 'options')),
    ).thenThrow(StateError('gone'));
    final result = await client.invoke('render', {}).result as McpFailed;
    expect(result.confirmed, isFalse);
  });

  test('keeps child credentials out of reported tool errors', () async {
    final child = BestieMcpClient(
      wire,
      transport,
      privateValues: const ['secret'],
    );
    when(() => wire.callTool(any(), options: any(named: 'options'))).thenAnswer(
      (_) async => const sdk.CallToolResult(
        content: [sdk.TextContent(text: 'invalid key secret')],
        isError: true,
      ),
    );
    final failure = await child.invoke('list', {}).result as McpFailed;
    expect(failure.message, isNot(contains('secret')));
  });

  test('a broken server is closed even when discovery fails', () async {
    when(() => wire.connect(transport)).thenThrow(const FormatException());
    expect(await client.discover(), isA<McpUnavailable>());
    await client.close();
    await client.close();
    verify(transport.close).called(1);
  });
}
