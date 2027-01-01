import 'dart:async';
import 'dart:convert';

import 'package:bestie_platform_abstractions/bestie_platform_abstractions.dart';
import 'package:built_in_server_client/built_in_server_client.dart';
import 'package:file/memory.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:local_server_protocol/local_server_protocol.dart';
import 'package:mocktail/mocktail.dart';
import 'package:process_host/process_host.dart';
import 'package:server_lifecycle/server_lifecycle.dart';

class MockLaunchLock extends Mock implements ProcessLock {}

class MockServerSpawner extends Mock implements ServerSpawner {}

/// A local inference server played over mock HTTP clients.
final class FakeServer {
  FakeServer() {
    lockOn(port);
    writeIndex(const [indexedModel]);
    when(
      () => spawner.spawn(any(), any()),
    ).thenAnswer((_) async => const ServerSpawnRefused('not here'));
  }

  /// How the server this fake starts ends, once [spawns] has been called.
  final spawnExit = Completer<ProcessExit>();

  /// How long a client waits for the exit of a server it started.
  static const lossGrace = Duration(milliseconds: 20);

  /// Lets the next spawn start a server, publishing its lock as pid 42.
  void spawns() {
    when(() => spawner.spawn(any(), any())).thenAnswer((_) async {
      lockOn(port);
      return ServerSpawned(pid: 42, exit: spawnExit.future);
    });
  }

  static const lockFile = '/bestie/run/server.lock';

  static const indexFile = '/bestie/models/index.json';

  static const indexedModel = ModelIndexEntry(
    localId: 'qwen',
    files: [IndexedFile(path: '/models/qwen.gguf', size: 1, modifiedMicros: 0)],
    displayName: 'Qwen',
    profileId: ModelProfileId.qwen3,
    architecture: 'qwen3',
    fileType: 'Q4_K_M',
    sizeBytes: 1,
    trainedContextLength: 40960,
    reasoning: ModelReasoningNone(),
    defaultSampling: ModelSamplingDefaults(),
    provenance: ModelScanned(root: '/models'),
    fingerprint: '00000000',
  );

  final fileSystem = MemoryFileSystem.test();
  final spawner = MockServerSpawner();
  final launchLock = MockLaunchLock();
  final requests = <http.Request>[];
  http.Response measurement = http.Response(
    '{"error":{"code":"not_found"}}',
    404,
  );
  final sessions = <StreamController<List<int>>>[];
  int port = 4100;
  int protocolVersion = bestieProtocolVersion;
  int? busyOwner;
  int sessionStatus = 200;

  /// How many session requests in a row find the server shutting down.
  int sessionsShuttingDown = 0;
  FutureOr<http.Response> Function(http.Request request)? loadAnswer;
  FutureOr<http.Response> Function(http.Request request)? closeAnswer;
  AgentOpenResult Function(String agentId) leaseAnswer = (_) =>
      const AgentOpened(claimedTokens: 0);

  void lockOn(int port) => fileSystem.file(lockFile)
    ..createSync(recursive: true)
    ..writeAsStringSync(
      jsonEncode({
        'pid': 42,
        'port': port,
        'protocol_version': bestieProtocolVersion,
      }),
    );

  /// Writes the model index the app keeps, listing [entries].
  void writeIndex(List<ModelIndexEntry> entries) => fileSystem.file(indexFile)
    ..createSync(recursive: true)
    ..writeAsStringSync(
      ModelIndex(version: ModelIndex.currentVersion, models: entries).toJson(),
    );

  void removeLock() => fileSystem.file(lockFile).deleteSync();

  /// The requests that reached [path], as `METHOD path`.
  List<String> callsTo(String path) => [
    for (final request in requests)
      if (request.url.path == path) '${request.method} ${request.url.path}',
  ];

  void emit(SessionEvent event) =>
      sessions.last.add(utf8.encode('data: ${event.toJson()}\n\n'));

  Future<void> endSession() => sessions.last.close();

  BuiltInServerClient client({
    Stream<IndexPublicationResult>? publications,
    bool ownsTransport = false,
  }) => BuiltInServerClient(
    publications: publications,
    acquire: (_) => launchLock,
    client: ownsTransport ? null : MockClient(_answer),
    sessionClientFactory: _sessionClient,
    inferenceClientFactory: () => MockClient(_answer),
    fileSystem: fileSystem,
    lockFile: lockFile,
    indexFile: indexFile,
    launch: _launch,
    pid: 77,
    spawner: spawner,
    startTimeout: const Duration(seconds: 2),
    lossGrace: lossGrace,
  );

  static const _launch = BuiltInServerLaunch(
    command: ProgramCommand(executable: 'bestie_server'),
    bestieDir: '/bestie',
    logFile: '/bestie/logs/server.log',
  );

  http.Client _sessionClient() => MockClient.streaming((request, _) async {
    if (sessionsShuttingDown > 0) {
      sessionsShuttingDown--;
      return http.StreamedResponse(
        Stream.value(utf8.encode(_shuttingDown)),
        503,
      );
    }
    if (busyOwner case final ownerPid?) {
      return http.StreamedResponse(
        Stream.value(utf8.encode(ServerBusy(ownerPid: ownerPid).toJson())),
        ServerBusy.statusCode,
      );
    }
    final body = StreamController<List<int>>();
    sessions.add(body);
    final opened = SessionOpened(ownerToken: 'token-${sessions.length}');
    body.add(utf8.encode('data: ${opened.toJson()}\n\n'));
    return http.StreamedResponse(body.stream, sessionStatus);
  });

  static final String _shuttingDown = jsonEncode({
    'error': {
      'message': 'The server is shutting down.',
      'type': 'server_error',
      'code': 'shutting_down',
    },
  });

  Future<http.Response> _answer(http.Request request) async {
    requests.add(request);
    final path = request.url.path;
    if (path == bestieMeasurePath) return measurement;
    if (path == bestieHealthPath) {
      return http.Response(
        HealthResponse(
          protocolVersion: protocolVersion,
          serverVersion: '0.1.0',
          pid: 42,
        ).toJson(),
        200,
      );
    }
    if (path == bestieGpuPath) {
      final command = GpuCommandMapper.fromJson(request.body);
      final reply = command is ReserveGpu
          ? GpuReserved(id: command.id, snapshotBytes: 0)
          : GpuReturned(id: command.id);
      return http.Response(reply.toJson(), 200);
    }
    if (path == bestieModelPath) {
      return request.method == 'POST' ? _load(request) : http.Response('', 200);
    }
    final agentId = Uri.decodeComponent(path.split('/').last);
    return request.method == 'POST'
        ? http.Response(leaseAnswer(agentId).toJson(), 200)
        : closeAnswer?.call(request) ?? http.Response('', 204);
  }

  FutureOr<http.Response> _load(http.Request request) {
    if (loadAnswer case final answer?) return answer(request);
    final load = ModelLoadRequestMapper.fromJson(request.body);
    return http.Response(
      ModelReady(
        identity: load.identity,
        contextSize: load.contextCap ?? 8192,
        maxAgents: load.maxAgents,
        deviceBytes: 1,
      ).toJson(),
      200,
    );
  }
}
