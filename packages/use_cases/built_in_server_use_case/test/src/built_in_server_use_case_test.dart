import 'dart:async';

import 'package:agent_repository/agent_repository.dart';
import 'package:built_in_server_client/built_in_server_client.dart';
import 'package:built_in_server_repository/built_in_server_repository.dart';
import 'package:built_in_server_use_case/built_in_server_use_case.dart';
import 'package:command_protocol/command_protocol.dart';
import 'package:config_protocol/config_protocol.dart';
import 'package:config_repository/testing.dart';
import 'package:fake_async/fake_async.dart';
import 'package:local_server_protocol/local_server_protocol.dart' show GpuHold;
import 'package:mocktail/mocktail.dart';
import 'package:provider_protocol/provider_protocol.dart' show ProviderModelRef;
import 'package:provider_repository/provider_repository.dart';
import 'package:test/test.dart';

final class _MockServerRepository extends Mock
    implements BuiltInServerRepository {}

final class _MockProviderRepository extends Mock
    implements ProviderRepository {}

final class _MockAgentRepository extends Mock implements AgentRepository {}

const _localModel = ProviderSettings(
  model: ProviderModelRef(providerId: 'local', modelId: 'qwen3-8b'),
  maxAgents: 3,
);

const _hostedModel = ProviderSettings(
  model: ProviderModelRef(providerId: 'openrouter', modelId: 'org/model'),
  maxAgents: 3,
);

final class _Harness {
  _Harness({Map<String, Object?> values = const {}}) {
    config = FakeConfigRepository(values);
    when(() => server.gpuBusyChanges).thenAnswer((_) => gpuChanges.stream);
    when(() => server.gpuBusy).thenAnswer((_) => gpuBusy);
    when(() => server.status).thenAnswer((_) => serverStatus);
    when(
      () => server.statusStream,
    ).thenAnswer((_) => serverChanges.stream);
    when(() => server.configure(any())).thenReturn(null);
    when(server.start).thenAnswer((_) async {});
    when(server.stop).thenAnswer((_) async {});
    when(server.restart).thenAnswer((_) async {});
    when(() => providers.settings).thenAnswer((_) => settings);
    when(providers.reconnect).thenReturn(null);
    when(
      () => agents.modelSwitchAvailability,
    ).thenAnswer((_) => switchChanges.stream);
    when(() => agents.canSwitchModels).thenAnswer((_) => canSwitch);
    useCase = BuiltInServerUseCase(
      config: config,
      configKeys: BuiltInServerConfigKeys.defaults(),
      server: server,
      providers: providers,
      agents: agents,
      providerId: 'local',
    );
  }

  final server = _MockServerRepository();
  final providers = _MockProviderRepository();
  final agents = _MockAgentRepository();
  final gpuChanges = StreamController<bool>.broadcast();
  bool gpuBusy = false;
  final serverChanges = StreamController<BuiltInServerStatus>.broadcast();
  final switchChanges = StreamController<bool>.broadcast();
  late final FakeConfigRepository config;
  late final BuiltInServerUseCase useCase;
  BuiltInServerStatus serverStatus = const ServerOffline();
  ProviderSettings? settings;
  bool canSwitch = true;

  void report(BuiltInServerStatus status) {
    serverStatus = status;
    serverChanges.add(status);
  }

  void allowSwitch({required bool available}) {
    canSwitch = available;
    switchChanges.add(available);
  }

  Command command(String id) =>
      useCase.commands.singleWhere((command) => command.id == id);

  CommandFlow flow(String id) => command(id).body as CommandFlow;

  Future<CommandResult> invoke(String id) =>
      flow(id).invoke(const Answers.empty());

  List<ModelLoadOptions> get configured => verify(
    () => server.configure(captureAny()),
  ).captured.cast<ModelLoadOptions>();
}

void main() {
  test('headless recovery requires fresh matching confirmation', () async {
    final server = _MockServerRepository();
    const check = GpuVerificationNeeded(GpuHold(token: 'current'));
    const complete = GpuRecoveryComplete('cleared');
    Future<GpuRecovery> recover(String? token) =>
        BuiltInServerUseCase.recoverGpu(server, token);
    when(server.inspectGpu).thenAnswer((_) async => check);
    expect(await recover(null), check);
    expect(await recover('old'), isA<GpuRecoveryFailed>());
    verifyNever(() => server.recoverGpu(check));
    when(() => server.recoverGpu(check)).thenAnswer((_) async => complete);
    expect(await recover('current'), complete);
    when(server.inspectGpu).thenAnswer((_) async => complete);
    expect(await recover('current'), isA<GpuRecoveryFailed>());
    when(
      server.inspectGpu,
    ).thenAnswer((_) async => const GpuRecoveryFailed('busy'));
    expect(await recover('current'), isA<GpuRecoveryFailed>());
    verify(() => server.recoverGpu(check)).called(1);
  });
  setUpAll(() => registerFallbackValue(ModelLoadOptions.defaults));

  group('BuiltInServerConfigKeys', () {
    final keys = BuiltInServerConfigKeys.defaults();

    test('keeps the cap where it was stored, uncapped by default', () {
      expect(keys.contextCap.id, 'provider.local.context_cap');
      expect(keys.contextCap.path, ['provider', 'local', 'contextCap']);
      expect(keys.contextCap.defaultValue(), 0);
      expect(keys.contextCap.field.label, 'Context cap');
      expect(keys.contextCap.field.secret, isFalse);
      expect(keys.optionsKeys, [keys.contextCap, keys.kvCacheType]);
    });

    test('keeps the KV cache type by name, q8_0 by default', () {
      expect(keys.kvCacheType.id, 'provider.local.kv_cache_type');
      expect(keys.kvCacheType.path, ['provider', 'local', 'kvCacheType']);
      expect(keys.kvCacheType.defaultValue(), KvCacheType.q8_0);
      expect(keys.kvCacheType.codec.decode('q4_0'), KvCacheType.q4_0);
      expect(keys.kvCacheType.codec.encode(KvCacheType.f16), 'f16');
      final field = keys.kvCacheType.field as EnumField<KvCacheType>;
      expect(field.options(), KvCacheType.values);
      expect(field.optionLabel(KvCacheType.q4_0), 'q4_0');
    });
  });

  group('BuiltInServerUseCase', () {
    test('configures the server from config, then starts it', () {
      final harness = _Harness(
        values: {
          'provider.local.context_cap': 8192,
          'provider.local.kv_cache_type': KvCacheType.q4_0,
        },
      );

      verifyInOrder([
        () => harness.server.configure(
          const ModelLoadOptions(
            contextCap: 8192,
            kvCacheType: KvCacheType.q4_0,
          ),
        ),
        harness.server.start,
      ]);
      expect(harness.useCase.options.contextCap, 8192);
    });

    test('leaves the context uncapped when the cap is zero', () {
      final harness = _Harness();

      expect(harness.useCase.options, ModelLoadOptions.defaults);
    });

    test('reconfigures when the cap changes', () async {
      final harness = _Harness();
      harness.config['provider.local.context_cap'] = 4096;
      await pumpEventQueue();

      expect(harness.configured, [
        ModelLoadOptions.defaults,
        const ModelLoadOptions(contextCap: 4096, kvCacheType: KvCacheType.q8_0),
      ]);
    });

    test('ignores other keys', () async {
      final harness = _Harness();
      harness.config['app.theme'] = 'dark';
      await pumpEventQueue();

      expect(harness.configured, hasLength(1));
    });

    test('contributes the server group', () {
      final harness = _Harness();
      const stop =
          '⏻ Stop built-in server · Unload the model, free its memory and '
          'stop the server';
      const restart =
          '↻ Restart built-in server · Start the server afresh and load the '
          'model again';

      expect(
        harness.useCase.commands.map(
          (command) =>
              '${command.glyph} ${command.title} · ${command.description}',
        ),
        [stop, restart],
      );
      expect(
        harness.useCase.commands.map((command) => command.group).toSet(),
        {BuiltInServerUseCase.group},
      );
      expect(BuiltInServerUseCase.group, 'Built-in server');
      expect(
        harness.flow('server.stop').running,
        'Stopping the built-in server…',
      );
      expect(
        harness.flow('server.restart').running,
        'Restarting the built-in server…',
      );
      expect(harness.flow('server.stop').next(const Answers.empty()), isNull);
    });

    group('stop', () {
      test('follows the server and model switch availability', () async {
        final harness = _Harness();
        final availability = <Availability>[];
        final subscription = harness
            .command('server.stop')
            .availability
            .listen(availability.add);
        await pumpEventQueue();
        expect(
          (availability.last as Unavailable).reason,
          'built-in server is not running',
        );

        harness.report(const ServerIdle());
        await pumpEventQueue();
        expect(availability.last, isA<Available>());

        harness.allowSwitch(available: false);
        await pumpEventQueue();
        expect((availability.last as Unavailable).reason, 'turn in progress');
        await subscription.cancel();
      });

      test('is unavailable while the server cannot be held', () async {
        final harness = _Harness();
        for (final status in const [
          ServerTaken(ownerPid: 12),
          ServerIncompatible(protocolVersion: 2, serverVersion: '1.0'),
          ServerFailed(reason: 'no binary'),
        ]) {
          harness.serverStatus = status;
          expect(
            await harness.invoke('server.stop'),
            isA<CommandRejected>().having(
              (rejected) => rejected.reason,
              'reason',
              'built-in server is not running',
            ),
          );
        }
        verifyNever(harness.server.stop);
      });

      test("stops the server; the app's model learns from it", () async {
        final harness = _Harness()
          ..serverStatus = const ServerIdle()
          ..settings = _localModel;

        expect(await harness.invoke('server.stop'), isA<CommandRan>());

        verify(harness.server.stop).called(1);
        verifyNever(harness.providers.stop);
      });

      test('refuses under a running turn', () async {
        final harness = _Harness()
          ..serverStatus = const ServerIdle()
          ..canSwitch = false;

        expect(
          await harness.invoke('server.stop'),
          isA<CommandRejected>().having(
            (rejected) => rejected.reason,
            'reason',
            'turn in progress',
          ),
        );
        verifyNever(harness.server.stop);
      });

      test('reports the server at a drawable pace', () {
        fakeAsync((async) {
          final harness = _Harness();
          final statuses = <String?>[];
          harness
              .command('server.stop')
              .status
              .listen(
                (status) => statuses.add(
                  status?.spans.map((span) => span.text).join(),
                ),
              );
          async.flushMicrotasks();

          harness.report(const ServerTaken(ownerPid: 4121));
          async.flushMicrotasks();
          expect(statuses.last, '⚠ in use elsewhere');

          async.elapse(BuiltInServerUseCase.statusInterval);
          for (final progress in [.1, .2, .3]) {
            harness.report(
              ServerLoading(localId: 'qwen3-8b', progress: progress),
            );
          }
          async.flushMicrotasks();
          expect(statuses.last, '◑ loading qwen3-8b 10%');
          async.elapse(BuiltInServerUseCase.statusInterval);
          expect(statuses.last, '◑ loading qwen3-8b 30%');
          expect(statuses, isNot(contains('◑ loading qwen3-8b 20%')));
        });
      });
    });

    test('idle agents cannot interrupt an exclusive tool', () async {
      final harness = _Harness()..serverStatus = const ServerIdle();
      for (final id in ['server.stop', 'server.restart']) {
        final seen = <Availability>[];
        final sub = harness.command(id).availability.listen(seen.add);
        await pumpEventQueue();
        expect(seen.last, isA<Available>());
        harness.gpuChanges.add(harness.gpuBusy = true);
        await pumpEventQueue();
        expect(seen.last, isA<Unavailable>());
        expect(await harness.invoke(id), isA<CommandRejected>());
        harness.gpuChanges.add(harness.gpuBusy = false);
        await pumpEventQueue();
        expect(seen.last, isA<Available>());
        await sub.cancel();
      }
      verifyNever(harness.server.restart);
      verifyNever(harness.server.stop);
    });

    group('restart', () {
      test('waits for the repository to allow model changes', () async {
        final harness = _Harness();
        final availability = <Availability>[];
        final subscription = harness
            .command('server.restart')
            .availability
            .listen(availability.add);
        await pumpEventQueue();
        expect(availability.last, isA<Available>());

        harness.allowSwitch(available: false);
        await pumpEventQueue();
        expect((availability.last as Unavailable).reason, 'turn in progress');
        expect(
          await harness.invoke('server.restart'),
          isA<CommandRejected>().having(
            (rejected) => rejected.reason,
            'reason',
            'turn in progress',
          ),
        );
        verifyNever(harness.server.restart);
        await subscription.cancel();
      });

      test("restarts, then loads the app's model again", () async {
        final harness = _Harness()..settings = _localModel;

        expect(await harness.invoke('server.restart'), isA<CommandRan>());

        verifyInOrder([harness.server.restart, harness.providers.reconnect]);
        verifyNever(harness.providers.stop);
      });

      test("leaves the app's model be when it runs elsewhere", () async {
        final harness = _Harness()..settings = _hostedModel;

        expect(await harness.invoke('server.restart'), isA<CommandRan>());

        verify(harness.server.restart).called(1);
        verifyNever(harness.providers.reconnect);
      });
    });

    test('dispose stops following config', () async {
      final harness = _Harness();

      await harness.useCase.dispose();
      harness.config['provider.local.context_cap'] = 4096;
      await pumpEventQueue();

      expect(harness.configured, hasLength(1));
    });
  });
}
