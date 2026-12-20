import 'dart:async';
import 'dart:convert';

import 'package:acp_dart/acp_dart.dart' as acp;
import 'package:agents_use_case/agents_use_case.dart';
import 'package:bestie/src/acp/acp_agent.dart';
import 'package:conversation_protocol/conversation_protocol.dart';
import 'package:mocktail/mocktail.dart';
import 'package:sandbox_use_case/sandbox_use_case.dart';
import 'package:test/test.dart';

class _Sessions extends Mock implements AcpSessions {}

class _Agents extends Mock implements AgentsUseCase {}

class _Sandbox extends Mock implements SandboxUseCase {}

void main() {
  late _Sessions sessions;
  late _Agents agents;
  late _Sandbox sandbox;
  late StreamController<TurnEvent> events;
  late StreamController<List<int>> input;
  late StreamIterator<Map<String, dynamic>> output;
  late acp.AppContext connection;
  late AcpAgent agent;
  final cwd = Uri.base.toFilePath();

  void send(int? id, String method, Map<String, Object?> params) {
    input.add(
      utf8.encode(
        '${jsonEncode({
          'jsonrpc': '2.0',
          'id': ?id,
          'method': method,
          'params': params,
        })}\n',
      ),
    );
  }

  Future<Map<String, dynamic>> read() async {
    expect(await output.moveNext(), isTrue);
    return output.current;
  }

  Future<void> start() async {
    send(1, 'initialize', {
      'protocolVersion': 1,
      'clientCapabilities': <String, Object?>{},
    });
    final init = await read();
    expect(init['result'], containsPair('protocolVersion', 1));
    send(2, 'session/new', {'cwd': cwd, 'mcpServers': <Object>[]});
    expect((await read())['result'], containsPair('sessionId', 'chat'));
  }

  void prompt(int id) => send(id, 'session/prompt', {
    'sessionId': 'chat',
    'prompt': [
      {'type': 'text', 'text': 'hello'},
    ],
  });

  setUp(() {
    input = StreamController<List<int>>();
    final bytes = StreamController<List<int>>();
    output = StreamIterator(
      bytes.stream
          .transform(utf8.decoder)
          .transform(const LineSplitter())
          .map((s) => jsonDecode(s) as Map<String, dynamic>),
    );
    sessions = _Sessions();
    agents = _Agents();
    sandbox = _Sandbox();
    events = StreamController<TurnEvent>.broadcast();
    when(() => agents.conversationId).thenReturn('chat');
    when(() => agents.turnEvents).thenAnswer((_) => events.stream);
    when(() => agents.prompt('hello')).thenAnswer((_) async => true);
    when(agents.cancel).thenAnswer((_) => events.add(const TurnStopped()));
    when(sessions.close).thenAnswer((_) async {});
    when(
      () => sessions.open(any()),
    ).thenAnswer((_) async => AcpConversation(agents, sandbox));
    agent = AcpAgent(sessions);
    connection = agent.connect(acp.ndJsonStream(input.stream, bytes.sink));
  });

  tearDown(() async {
    await input.close();
    await connection.closed;
    await agent.dispose();
    await output.cancel();
    await events.close();
  });

  test('streams before completion and supports the next turn', () async {
    await start();
    for (final id in [3, 4]) {
      prompt(id);
      await pumpEventQueue();
      events
        ..add(const TurnText('ok'))
        ..add(const TurnFinished());
      expect((await read())['method'], 'session/update');
      final reply = await read();
      expect(reply['id'], id);
      expect(reply['result'], containsPair('stopReason', 'end_turn'));
    }
  });

  test('rejects overlap and reads cancellation during generation', () async {
    await start();
    prompt(3);
    prompt(4);
    final rejected = await read();
    expect(rejected['id'], 4);
    expect(rejected, contains('error'));
    send(null, 'session/cancel', {'sessionId': 'chat'});
    expect((await read())['result'], containsPair('stopReason', 'cancelled'));
    prompt(5);
    await pumpEventQueue();
    events.add(const TurnFinished());
    expect((await read())['id'], 5);
  });

  test('rejects a relative workspace before opening anything', () async {
    send(1, 'initialize', {'protocolVersion': 1});
    await read();
    send(2, 'session/new', {'cwd': 'relative', 'mcpServers': <Object>[]});
    expect(await read(), contains('error'));
    verifyNever(() => sessions.open(any()));
  });
}
