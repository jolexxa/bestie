import 'dart:async';

import 'package:built_in_server_client/built_in_server_client.dart';
import 'package:built_in_server_repository/built_in_server_repository.dart';
import 'package:local_server_protocol/local_server_protocol.dart';
import 'package:mocktail/mocktail.dart';
import 'package:test/test.dart';
import 'package:tool_protocol/tool_protocol.dart';

final class _MockBuiltInServerClient extends Mock
    implements BuiltInServerClient {}

const _attached = BuiltInServerAttached(
  ownerToken: 'token',
  port: 4242,
  pid: 42,
);

const _entry = ModelIndexEntry(
  localId: 'qwen3-8b',
  files: [
    IndexedFile(path: '/models/qwen.gguf', size: 1024, modifiedMicros: 0),
  ],
  displayName: 'Qwen 3',
  profileId: ModelProfileId.qwen3,
  architecture: 'qwen3',
  fileType: 'Q4_K_M',
  sizeBytes: 1024,
  trainedContextLength: 32768,
  reasoning: ModelReasoningToggle(),
  defaultSampling: ModelSamplingDefaults(),
  provenance: ModelScanned(root: '/models'),
  fingerprint: 'abc',
);

const _installed = IndexPublished(
  ModelIndex(version: ModelIndex.currentVersion, models: [_entry]),
);
const _removed = IndexPublished(
  ModelIndex(version: ModelIndex.currentVersion, models: []),
);

const _ready = ModelReady(
  identity: LocalLoadIdentity(
    localId: 'qwen3-8b',
    profileId: ModelProfileId.qwen3,
    revision: 'v1',
  ),
  contextSize: 32768,
  maxAgents: 4,
  deviceBytes: 6100000000,
);

const _pool = PoolSnapshotEvent(
  contextSize: 32768,
  maxAgents: 4,
  agents: [
    PoolAgent(
      id: 'primary',
      kind: AgentLeaseKind.primary,
      claimedTokens: 8192,
      usedTokens: 10,
    ),
  ],
);

void main() {
  setUpAll(() => registerFallbackValue(ModelLoadOptions.defaults));

  late _MockBuiltInServerClient client;
  late StreamController<BuiltInServerConnection> connections;
  late StreamController<ModelStatus> models;
  late StreamController<PoolSnapshotEvent> pools;
  late BuiltInServerRepository repository;
  late StreamController<IndexPublicationResult> publications;

  setUp(() {
    client = _MockBuiltInServerClient();
    connections = StreamController<BuiltInServerConnection>.broadcast();
    models = StreamController<ModelStatus>.broadcast();
    pools = StreamController<PoolSnapshotEvent>.broadcast();
    when(() => client.connectionChanges).thenAnswer((_) => connections.stream);
    when(() => client.modelStatusChanges).thenAnswer((_) => models.stream);
    when(() => client.poolSnapshots).thenAnswer((_) => pools.stream);
    when(client.attach).thenAnswer((_) async => _attached);
    when(client.release).thenAnswer((_) async {});
    when(client.close).thenAnswer((_) async {});
    when(() => client.configure(any())).thenReturn(null);
    publications = StreamController<IndexPublicationResult>();
    repository = BuiltInServerRepository(
      client: client,
      publications: publications.stream,
    );
  });

  tearDown(() async {
    await connections.close();
    await models.close();
    await pools.close();
    await publications.close();
  });

  group('gpu', () {
    const call = ToolCallIdentity(
      conversationId: 'one',
      agentId: 'worker',
      responseId: 'r1',
      callId: 'a',
    );
    const abandoned = BuiltInServerAttached(
      ownerToken: 'second',
      port: 4242,
      pid: 42,
      gpuBlock: GpuHold(token: 'reservation', identity: call),
    );

    test('an unreadable reservation cannot be cleared', () async {
      when(client.attach).thenAnswer(
        (_) async => const BuiltInServerAttached(
          ownerToken: 'token',
          pid: 42,
          port: 4242,
          gpuBlock: GpuStateUnreadable('corrupt'),
        ),
      );
      expect(await repository.inspectGpu(), isA<GpuRecoveryFailed>());
    });

    test('a new owner invalidates an outstanding grant', () async {
      final answer = Completer<GpuReply>();
      when(
        () => client.controlGpu(const ReserveGpu(id: 1, maxSnapshotBytes: 1)),
      ).thenAnswer((_) => answer.future);
      final grant = repository.reserveGpu(maxSnapshotBytes: 1);
      connections.add(abandoned);
      await pumpEventQueue();
      answer.complete(const GpuReserved(id: 1, snapshotBytes: 0));
      expect(await grant, isA<GpuUnavailable>());
      expect(repository.gpuBusy, isTrue);
    });

    test('only the current grant can record a call', () async {
      when(
        () => client.controlGpu(const ReserveGpu(id: 1, maxSnapshotBytes: 1)),
      ).thenAnswer((_) async => const GpuReserved(id: 1, snapshotBytes: 0));
      when(
        () => client.controlGpu(const BindGpuCall(id: 1, identity: call)),
      ).thenAnswer(
        (_) async =>
            const GpuCallRecorded(id: 1, identity: call, released: false),
      );
      when(
        () => client.controlGpu(const ReleaseGpuCall(id: 1, identity: call)),
      ).thenAnswer(
        (_) async =>
            const GpuCallRecorded(id: 1, identity: call, released: true),
      );
      final grant =
          await repository.reserveGpu(maxSnapshotBytes: 1) as GpuAcquired;
      expect(await repository.bindGpuCall(grant, call), isTrue);
      expect(await repository.releaseGpuCall(grant, call), isTrue);
      connections.add(abandoned);
      await pumpEventQueue();
      expect(await repository.bindGpuCall(grant, call), isFalse);
      expect(repository.gpuBusy, isTrue);
    });

    test('requires exact confirmation of abandoned work', () async {
      expect(await repository.inspectGpu(), isA<GpuRecoveryComplete>());
      when(
        client.attach,
      ).thenAnswer((_) async => const BuiltInServerDisconnected());
      expect(await repository.inspectGpu(), isA<GpuRecoveryFailed>());
      when(client.attach).thenAnswer((_) async => abandoned);
      connections.add(abandoned);
      final hold = await repository.inspectGpu() as GpuVerificationNeeded;
      await pumpEventQueue();
      when(
        () => client.controlGpu(const RecoverGpu(id: 1, token: 'reservation')),
      ).thenAnswer((_) async => const GpuRefused(id: 1, message: 'busy'));
      expect(
        await repository.recoverGpu(hold),
        isA<GpuRecoveryFailed>(),
      );
      expect(repository.gpuBusy, isTrue);
      when(
        () => client.controlGpu(const RecoverGpu(id: 2, token: 'reservation')),
      ).thenAnswer((_) async => const GpuReturned(id: 2));
      expect(
        await repository.recoverGpu(hold),
        isA<GpuRecoveryComplete>(),
      );
      expect(repository.gpuBusy, isFalse);
    });

    test('protects the server until confirmed clean on reconnect', () async {
      final changes = <bool>[];
      final sub = repository.gpuBusyChanges.listen(changes.add);
      when(
        () => client.controlGpu(const ReserveGpu(id: 1, maxSnapshotBytes: 1)),
      ).thenAnswer((_) async => const GpuReserved(id: 1, snapshotBytes: 0));
      when(
        () => client.controlGpu(const ReturnGpu(id: 1)),
      ).thenAnswer((_) async => throw StateError('lost'));
      final pending = repository.reserveGpu(maxSnapshotBytes: 1);
      expect(repository.gpuBusy, isTrue);
      expect(
        await repository.reserveGpu(maxSnapshotBytes: 1),
        isA<GpuUnavailable>(),
      );
      final returning = repository.returnGpu(await pending as GpuAcquired);
      expect(repository.gpuBusy, isTrue);
      expect(await returning, isA<GpuReleaseFailed>());
      expect(repository.gpuBusy, isTrue);
      connections.add(_attached);
      await pumpEventQueue();
      expect(repository.gpuBusy, isFalse);
      await pumpEventQueue();
      expect(changes, [false, true, false]);
      await sub.cancel();
      when(
        () => client.controlGpu(const ReserveGpu(id: 2, maxSnapshotBytes: 1)),
      ).thenAnswer((_) async => throw StateError('lost'));
      expect(
        await repository.reserveGpu(maxSnapshotBytes: 1),
        isA<GpuUnavailable>(),
      );
      expect(repository.gpuBusy, isTrue);
    });
    test('only reports resume when a model actually returns', () async {
      final events = <ModelResume>[];
      final subscription = repository.resumes.listen(events.add);
      for (final id in [1, 2]) {
        when(
          () => client.controlGpu(ReserveGpu(id: id, maxSnapshotBytes: 123)),
        ).thenAnswer(
          (_) async => GpuReserved(id: id, snapshotBytes: id == 1 ? 0 : 111),
        );
        when(
          () => client.controlGpu(ReturnGpu(id: id)),
        ).thenAnswer((_) async => GpuReturned(id: id));
        final held =
            await repository.reserveGpu(maxSnapshotBytes: 123) as GpuAcquired;
        expect(await repository.returnGpu(held), isA<GpuReleased>());
      }
      expect(events, [isA<ModelResumeStarted>(), isA<ModelResumeFinished>()]);
      expect(events.map((e) => e.id), [2, 2]);
      await subscription.cancel();
    });
    test('refuses ambiguous grants and exposes release failures', () async {
      for (final reply in <GpuReply>[
        const GpuRefused(id: 1, message: 'busy'),
        const GpuRecoveryRequired(id: 2, message: 'unknown'),
        const GpuReturned(id: 3),
      ]) {
        connections.add(_attached);
        await pumpEventQueue();
        when(
          () =>
              client.controlGpu(ReserveGpu(id: reply.id, maxSnapshotBytes: 1)),
        ).thenAnswer((_) async => reply);
        expect(
          await repository.reserveGpu(maxSnapshotBytes: 1),
          isA<GpuUnavailable>(),
        );
      }
      for (final reply in <GpuReply>[
        const GpuRefused(id: 4, message: 'busy'),
        const GpuRecoveryRequired(id: 5, message: 'unknown'),
        const GpuReserved(id: 6, snapshotBytes: 123),
      ]) {
        connections.add(_attached);
        await pumpEventQueue();
        when(
          () =>
              client.controlGpu(ReserveGpu(id: reply.id, maxSnapshotBytes: 1)),
        ).thenAnswer(
          (_) async => GpuReserved(id: reply.id, snapshotBytes: 123),
        );
        final held =
            await repository.reserveGpu(maxSnapshotBytes: 1) as GpuAcquired;
        expect(
          await repository.reserveGpu(maxSnapshotBytes: 1),
          isA<GpuUnavailable>(),
        );
        when(
          () => client.controlGpu(ReturnGpu(id: reply.id)),
        ).thenAnswer((_) async => reply);
        expect(
          await repository.returnGpu(GpuAcquired(reply.id, evicted: true)),
          isA<GpuReleaseFailed>(),
        );
        expect(
          await repository.returnGpu(held),
          isA<GpuReleaseFailed>(),
        );
      }
    });
  });

  group('status', () {
    test('starts offline', () {
      expect((repository.status as ServerOffline).cause, isA<NotYetAttached>());
    });

    test('follows the connection to the server', () async {
      final seen = <BuiltInServerStatus>[];
      final subscription = repository.statusStream.listen(seen.add);
      await pumpEventQueue();

      connections
        ..add(const BuiltInServerAttaching())
        ..add(_attached)
        ..add(
          const BuiltInServerDisconnected(
            cause: AttachFailed('server went away'),
          ),
        );
      await pumpEventQueue();
      await subscription.cancel();

      expect(seen, [
        isA<ServerOffline>(),
        isA<ServerStarting>(),
        isA<ServerIdle>(),
        isA<ServerOffline>().having(
          (status) => status.cause,
          'cause',
          isA<AttachFailed>().having(
            (cause) => cause.reason,
            'reason',
            'server went away',
          ),
        ),
      ]);
    });

    test('says why the server could not be taken', () async {
      connections.add(const BuiltInServerBusy(ownerPid: 12));
      await pumpEventQueue();
      expect((repository.status as ServerTaken).ownerPid, 12);

      connections.add(
        const BuiltInServerVersionMismatch(
          protocolVersion: 2,
          serverVersion: '1.4.0',
        ),
      );
      await pumpEventQueue();
      final incompatible = repository.status as ServerIncompatible;
      expect(incompatible.protocolVersion, 2);
      expect(incompatible.serverVersion, '1.4.0');

      connections.add(const BuiltInServerSpawnFailed(reason: 'no binary'));
      await pumpEventQueue();
      expect((repository.status as ServerFailed).reason, 'no binary');
    });

    test('follows the model while the server is held', () async {
      connections.add(_attached);
      models.add(const ModelFitting(localId: 'qwen3-8b'));
      await pumpEventQueue();
      expect((repository.status as ServerFitting).localId, 'qwen3-8b');

      models.add(const ModelLoading(localId: 'qwen3-8b', progress: 0.5));
      await pumpEventQueue();
      final loading = repository.status as ServerLoading;
      expect(loading.localId, 'qwen3-8b');
      expect(loading.progress, 0.5);

      models.add(_ready);
      await pumpEventQueue();
      final serving = repository.status as ServerServing;
      expect(serving.localId, 'qwen3-8b');
      expect(serving.contextSize, 32768);
      expect(serving.maxAgents, 4);
      expect(serving.deviceBytes, 6100000000);
      expect(serving.leased, isNull);

      models.add(ModelFailed(identity: _entry.identity, reason: 'oom'));
      await pumpEventQueue();
      final failed = repository.status as ServerModelFailed;
      expect(failed.localId, 'qwen3-8b');
      expect(failed.reason, 'oom');

      models.add(const ModelUnloaded());
      await pumpEventQueue();
      expect(repository.status, isA<ServerIdle>());
    });

    test(
      'holds both files from fitting until a failed load releases them',
      () async {
        connections.add(_attached);
        final identity = _ready.identity.copyWith(
          projector: const ProjectorIdentity(id: 'vision', revision: 'r1'),
          profileId: ModelProfileId.qwen4exp,
        );
        for (final status in [
          ModelFitting(localId: identity.localId, projectorId: 'vision'),
          ModelLoading(
            localId: identity.localId,
            projectorId: 'vision',
            progress: 0.5,
          ),
          _ready.copyWith(
            identity: identity,
            placement: ProjectorPlacement.gpu,
          ),
        ]) {
          models.add(status);
          await pumpEventQueue();
          expect(repository.status.holds(identity.localId), isTrue);
          expect(repository.status.holds('vision'), isTrue);
          expect(repository.status.holds('other'), isFalse);
        }
        models.add(ModelFailed(identity: identity, reason: 'oom'));
        await pumpEventQueue();
        expect(repository.status.holds(identity.localId), isFalse);
        expect(repository.status.holds('vision'), isFalse);
      },
    );

    test('forgets a load error only once removal is confirmed', () async {
      connections.add(_attached);
      models.add(ModelFailed(identity: _entry.identity, reason: 'oom'));
      await pumpEventQueue();
      publications
        ..add(_installed)
        ..add(const IndexPublicationFailed('scan failed'));
      await pumpEventQueue();
      expect(repository.status, isA<ServerModelFailed>());

      publications.add(_removed);
      await pumpEventQueue();
      expect(repository.status, isA<ServerIdle>());
      publications.add(_installed);
      await pumpEventQueue();
      expect(repository.status, isA<ServerIdle>());
      verifyNever(client.release);
    });

    test(
      'ignores a late failure for an older revision of the same ID',
      () async {
        connections.add(_attached);
        publications.add(_installed);
        await pumpEventQueue();
        models.add(
          ModelFailed(
            identity: _entry.identity.copyWith(revision: 'old'),
            reason: 'oom',
          ),
        );
        await pumpEventQueue();
        expect(repository.status, isA<ServerIdle>());
      },
    );

    test('removing files never hides a running model', () async {
      connections.add(_attached);
      models.add(_ready);
      await pumpEventQueue();
      publications.add(_removed);
      await pumpEventQueue();
      expect(repository.status, isA<ServerServing>());
    });

    test('counts the agents leased on the served model', () async {
      connections.add(_attached);
      models.add(_ready);
      pools.add(_pool);
      await pumpEventQueue();

      expect((repository.status as ServerServing).leased, 1);
    });

    test('leaves the model out while the server is not held', () async {
      models.add(_ready);
      await pumpEventQueue();

      expect(repository.status, isA<ServerOffline>());
    });
  });

  test('start takes the server', () async {
    await repository.start();

    verify(client.attach).called(1);
  });

  test('stop lets the server go', () async {
    await repository.stop();

    verify(client.release).called(1);
  });

  test('restart lets the server go, then takes it again', () async {
    await repository.restart();

    verifyInOrder([client.release, client.attach]);
  });

  test('configure hands the load options to the client', () {
    const options = ModelLoadOptions(
      contextCap: 8192,
      kvCacheType: KvCacheType.q8_0,
    );

    repository.configure(options);

    verify(() => client.configure(options)).called(1);
  });

  test('dispose closes the client and stops following it', () async {
    await repository.dispose();

    verify(client.close).called(1);
    expect(connections.hasListener, isFalse);
    expect(models.hasListener, isFalse);
    expect(pools.hasListener, isFalse);
    expect(publications.hasListener, isFalse);
    await expectLater(repository.statusStream, emitsThrough(emitsDone));
  });
}
