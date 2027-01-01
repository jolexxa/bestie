import 'dart:async';
import 'dart:convert';

import 'package:built_in_server_client/src/models/built_in_server_connection.dart';
import 'package:built_in_server_client/src/models/server_results.dart';
import 'package:built_in_server_client/src/server_api.dart';
import 'package:completion_protocol/completion_protocol.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:local_server_protocol/local_server_protocol.dart';
import 'package:test/test.dart';
import 'package:tool_protocol/tool_protocol.dart' show ToolCallIdentity;

void main() {
  const owner = BuiltInServerAttached(ownerToken: 'token', port: 4100, pid: 42);
  const ready = ModelReady(
    identity: LocalLoadIdentity(
      localId: 'qwen',
      profileId: ModelProfileId.qwen3,
      revision: 'v1',
    ),
    contextSize: 8192,
    maxAgents: 3,
    deviceBytes: 1024,
  );
  const request = ModelLoadRequest(
    identity: LocalLoadIdentity(
      localId: 'qwen',
      profileId: ModelProfileId.qwen3,
      revision: 'v1',
    ),
    maxAgents: 3,
  );
  const primary = AgentIdentity(
    id: 'primary:1',
    kind: AgentIdentityKind.primary,
  );
  const subagent = AgentIdentity(
    id: 'subagent:2',
    kind: AgentIdentityKind.subagent,
  );
  final requests = <http.Request>[];

  ServerApi apiAnswering(
    FutureOr<http.Response> Function(http.Request request) answer,
  ) => ServerApi(
    client: MockClient((request) async {
      requests.add(request);
      return answer(request);
    }),
  );

  http.Response error(int status, String message) => http.Response(
    jsonEncode({
      'error': {'message': message},
    }),
    status,
  );

  setUp(requests.clear);

  test(
    'requires a matching owner acknowledgement before granting the GPU',
    () async {
      const command = ReserveGpu(id: 3, maxSnapshotBytes: 100);
      const granted = GpuReserved(id: 3, snapshotBytes: 40);
      final api = apiAnswering((_) => http.Response(granted.toJson(), 200));
      expect(await api.controlGpu(owner, command), granted);
      expect(requests.single.headers[bestieOwnerHeader], owner.ownerToken);
      expect(GpuCommandMapper.fromJson(requests.single.body), command);
      for (final response in [
        error(503, 'gone'),
        http.Response('not json', 200),
        http.Response(
          const GpuReserved(id: 2, snapshotBytes: 40).toJson(),
          200,
        ),
        http.Response(const GpuReturned(id: 3).toJson(), 200),
      ]) {
        expect(
          await apiAnswering((_) => response).controlGpu(owner, command),
          isA<GpuRecoveryRequired>(),
        );
      }
    },
  );

  test('GPU acknowledgements must match call and operation', () async {
    const call = ToolCallIdentity(
      conversationId: 'one',
      agentId: 'worker',
      responseId: 'r',
      callId: 'c',
    );
    const bind = BindGpuCall(id: 1, identity: call);
    const release = ReleaseGpuCall(id: 1, identity: call);
    const bound = GpuCallRecorded(id: 1, identity: call, released: false);
    const released = GpuCallRecorded(id: 1, identity: call, released: true);
    Future<GpuReply> send(GpuCommand command, GpuReply reply) => apiAnswering(
      (_) => http.Response(reply.toJson(), 200),
    ).controlGpu(owner, command);
    expect(await send(bind, bound), bound);
    expect(await send(release, released), released);
    expect(await send(bind, released), isA<GpuRecoveryRequired>());
    expect(await send(release, bound), isA<GpuRecoveryRequired>());
    expect(
      await send(
        release,
        released.copyWith(identity: call.copyWith(conversationId: 'other')),
      ),
      isA<GpuRecoveryRequired>(),
    );
    expect(
      await send(const ReturnGpu(id: 1), released),
      isA<GpuRecoveryRequired>(),
    );
    expect(
      await send(
        const RecoverGpu(id: 1, token: 'token'),
        const GpuReturned(id: 1),
      ),
      isA<GpuReturned>(),
    );
    expect(
      await send(release, const GpuRefused(id: 1, message: 'failed')),
      isA<GpuRefused>(),
    );
  });

  group('load', () {
    test('rejects a ready response for another revision', () async {
      final stale = ready.copyWith(
        identity: ready.identity.copyWith(revision: 'old'),
      );
      final api = apiAnswering((_) => http.Response(stale.toJson(), 200));
      expect(await api.load(owner, request), isA<ModelLoadFailed>());
    });

    test('loads as the owner and returns the ready model', () async {
      final api = apiAnswering((_) => http.Response(ready.toJson(), 200));

      final loaded = await api.load(owner, request);

      expect((loaded as ModelLoaded).ready, ready);
      final sent = requests.single;
      expect(sent.method, 'POST');
      expect(sent.url.path, bestieModelPath);
      expect(sent.headers[bestieOwnerHeader], 'token');
      expect(sent.headers['Content-Type'], startsWith('application/json'));
      expect(ModelLoadRequestMapper.fromJson(sent.body), request);
    });

    test('fails when the server answers with another status', () async {
      final api = apiAnswering(
        (_) => http.Response(
          ModelFailed(identity: request.identity, reason: 'oom').toJson(),
          200,
        ),
      );

      final loaded = await api.load(owner, request);

      expect(
        (loaded as ModelLoadFailed).reason,
        'The server answered the load with ModelFailed.',
      );
    });

    test('reports the error the server gives', () async {
      final api = apiAnswering((_) => error(409, 'not the owner'));

      final loaded = await api.load(owner, request);

      expect((loaded as ModelLoadFailed).reason, 'not the owner');
    });

    test('reports an unreachable server', () async {
      final api = apiAnswering(
        (_) => throw http.ClientException('refused'),
      );

      final loaded = await api.load(owner, request);

      expect((loaded as ModelLoadFailed).reason, 'refused');
    });
  });

  group('unload', () {
    test('unloads as the owner', () async {
      final api = apiAnswering((_) => http.Response('', 200));

      expect(await api.unload(owner), isA<ModelUnloadSucceeded>());
      expect(requests.single.method, 'DELETE');
      expect(requests.single.url.path, bestieModelPath);
      expect(requests.single.headers[bestieOwnerHeader], 'token');
    });

    test('reports the error the server gives', () async {
      final api = apiAnswering((_) => error(403, 'not the owner'));

      final unloaded = await api.unload(owner);

      expect((unloaded as ModelUnloadFailed).reason, 'not the owner');
    });

    test('reports an unreachable server', () async {
      final api = apiAnswering(
        (_) => throw http.ClientException('refused'),
      );

      final unloaded = await api.unload(owner);

      expect((unloaded as ModelUnloadFailed).reason, 'refused');
    });
  });

  group('openLease', () {
    http.Response answered(AgentOpenResult result) =>
        http.Response(result.toJson(), 200);

    test('opens a primary lease as the owner', () async {
      final api = apiAnswering(
        (_) => answered(const AgentOpened(claimedTokens: 0)),
      );

      final opened = await api.openLease(owner, primary);

      expect((opened as AgentSessionOpened).claimedTokens, 0);
      final sent = requests.single;
      expect(sent.method, 'POST');
      expect(sent.url.path, bestieAgentPath('primary:1'));
      expect(sent.headers[bestieOwnerHeader], 'token');
      expect(
        AgentOpenRequestMapper.fromJson(sent.body).kind,
        AgentLeaseKind.primary,
      );
    });

    test('opens a subagent lease with its claim', () async {
      final api = apiAnswering(
        (_) => answered(const AgentOpened(claimedTokens: 4096)),
      );

      final opened = await api.openLease(owner, subagent);

      expect((opened as AgentSessionOpened).claimedTokens, 4096);
      expect(
        AgentOpenRequestMapper.fromJson(requests.single.body).kind,
        AgentLeaseKind.subagent,
      );
    });

    test('reports a full pool', () async {
      final api = apiAnswering((_) => answered(const AgentNoCapacity()));

      expect(
        await api.openLease(owner, subagent),
        isA<AgentSessionNoCapacity>(),
      );
    });

    test('reports a claim the context cannot hold', () async {
      final api = apiAnswering(
        (_) => answered(const AgentInsufficientClaim()),
      );

      expect(
        await api.openLease(owner, subagent),
        isA<AgentSessionInsufficientClaim>(),
      );
    });

    test('fails with the error the server gives', () async {
      final api = apiAnswering((_) => error(503, 'no model loaded'));

      final opened = await api.openLease(owner, primary);

      expect((opened as AgentSessionFailed).message, 'no model loaded');
    });

    test('fails when the server is unreachable', () async {
      final api = apiAnswering(
        (_) => throw http.ClientException('refused'),
      );

      final opened = await api.openLease(owner, primary);

      expect((opened as AgentSessionFailed).message, 'refused');
    });
  });

  group('closeLease', () {
    test('closes the lease as the owner', () async {
      final api = apiAnswering((_) => http.Response('', 204));

      await api.closeLease(owner, 'subagent:2');

      expect(requests.single.method, 'DELETE');
      expect(requests.single.url.path, bestieAgentPath('subagent:2'));
      expect(requests.single.headers[bestieOwnerHeader], 'token');
    });

    test('retains the failure when the server cannot be reached', () async {
      final api = apiAnswering(
        (_) => throw http.ClientException('refused'),
      );

      final result = await api.closeLease(owner, 'subagent:2');
      expect((result as AgentCloseFailed).message, 'refused');
    });
  });
}
