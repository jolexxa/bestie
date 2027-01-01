import 'dart:async';

import 'package:agent_runtime_protocol/agent_runtime_protocol.dart'
    show DisposeRuntimeFailed, DisposeRuntimeSucceeded;
import 'package:bestie/src/app/provider_session_use_case.dart';
import 'package:built_in_server_repository/built_in_server_repository.dart';
import 'package:built_in_server_use_case/built_in_server_use_case.dart';
import 'package:config_repository/testing.dart';
import 'package:local_models_repository/local_models_repository.dart';
import 'package:local_server_protocol/local_server_protocol.dart'
    show ModelIndex;
import 'package:mocktail/mocktail.dart';
import 'package:provider_protocol/provider_protocol.dart';
import 'package:provider_repository/provider_repository.dart';
import 'package:provider_use_case/provider_use_case.dart';
import 'package:test/test.dart';

class _Library extends Mock implements LocalModelsRepository {}

class _Providers extends Mock implements ProviderRepository {}

class _Server extends Mock implements BuiltInServerRepository {}

void main() {
  const model = ProviderModelRef(providerId: 'local', modelId: 'qwen');
  const failed = ProviderStatusFailed(
    model: model,
    failure: ProviderUnreachable('busy'),
  );
  late _Providers providers;
  late _Server server;
  late _Library library;
  const published = IndexPublished(
    ModelIndex(version: ModelIndex.currentVersion, models: []),
  );
  late ProviderSessionUseCase session;
  final keys = ProviderConfigKeys.defaults();
  late FakeConfigRepository config;
  final settings = keys.readSettings(
    FakeConfigRepository(),
    modelOverride: model.qualified,
  );

  setUp(() {
    config = FakeConfigRepository();
    addTearDown(config.dispose);
    providers = _Providers();
    server = _Server();
    library = _Library();
    when(library.prepareIndex).thenAnswer((_) async => published);
    session = ProviderSessionUseCase(
      library: library,
      localProviderId: 'local',
      config: config,
      keys: keys,
      serverKeys: BuiltInServerConfigKeys.defaults(),
      providers: providers,
      server: server,
    );
    when(
      providers.dispose,
    ).thenAnswer((_) async => const DisposeRuntimeSucceeded());
    when(server.dispose).thenAnswer((_) async {});
    when(() => providers.statusStream).thenAnswer((_) => Stream.value(failed));
  });

  test(
    'selection and retry resolve endpoints without saving the override',
    () async {
      config.seed({
        keys.model.global: 'local:qwen',
        keys.endpoints.collection.entry('team'): {
          'baseUrl': 'https://team.test/v1',
          'contextWindow': 65536,
        },
      });
      const override = 'team:other';
      when(
        () => providers.settings,
      ).thenReturn(keys.readSettings(config, modelOverride: override));
      when(() => providers.status).thenReturn(failed);
      await session.select(override);
      await session.select(override);
      verifyZeroInteractions(library);
      final endpoints = keys.readEndpoints(config);
      expect(endpoints.single.contextWindow, 65536);
      verify(() => providers.configureOpenAiEndpoints(endpoints)).called(2);
      expect(config[keys.model.id], 'local:qwen');
    },
  );

  test(
    'legacy endpoints resolve again on retry without migration writes',
    () async {
      config['provider.custom'] = {'baseUrl': 'https://old.test/v1'};
      when(() => providers.settings).thenReturn(null);
      await session.select('custom:model');
      await session.select('custom:model');
      final calls = verify(
        () => providers.configureOpenAiEndpoints(captureAny()),
      ).captured;
      expect(calls, hasLength(2));
      for (final endpoints
          in calls.cast<Iterable<OpenAiEndpointDefinition>>()) {
        expect(endpoints.single.id, 'custom');
        expect(endpoints.single.baseUrl, Uri.parse('https://old.test/v1'));
      }
      expect(config['provider.custom'], {'baseUrl': 'https://old.test/v1'});
      expect(keys.readEndpoints(config), isEmpty);
    },
  );

  test('does not launch local inference after a failed publication', () async {
    when(
      library.prepareIndex,
    ).thenAnswer((_) async => const IndexPublicationFailed('disk full'));
    final status =
        await session.select(model.qualified) as ProviderStatusFailed;
    expect(status.failure.message, contains('disk full'));
    verifyZeroInteractions(server);
    verifyZeroInteractions(providers);
  });

  test('disconnect during publication prevents a late load', () async {
    final pending = Completer<IndexPublicationResult>();
    when(library.prepareIndex).thenAnswer((_) => pending.future);
    when(() => providers.status).thenReturn(failed);
    final selecting = session.select(model.qualified);
    session.cancelStartup();
    pending.complete(published);
    expect(await selecting, isA<ProviderStatusUnconfigured>());
    verifyNever(() => providers.configure(settings));
    verifyZeroInteractions(server);
  });

  test('invalid overrides leave both providers alone', () async {
    expect(await session.select('bad'), isA<ProviderStatusUnconfigured>());
    verifyZeroInteractions(server);
    verifyZeroInteractions(providers);
  });

  test('returns the selected provider failure without falling back', () async {
    when(() => providers.settings).thenReturn(null);
    expect(await session.select(model.qualified), same(failed));
    verify(() => providers.configure(settings)).called(1);
    verifyNever(server.start);
  });

  test(
    'a new session can retry the same selection after a busy server',
    () async {
      when(() => providers.settings).thenReturn(settings);
      when(() => providers.status).thenReturn(failed);
      await session.select(model.qualified);
      verify(providers.reconnect).called(1);
    },
  );

  test('only interrupts startup while connecting', () {
    when(() => providers.status).thenReturn(failed);
    session.cancelStartup();
    verifyNever(providers.stop);
    when(
      () => providers.status,
    ).thenReturn(const ProviderStatusConnecting(model: model));
    session.cancelStartup();
    verify(providers.stop).called(1);
  });

  test(
    'shared inference keeps the model loaded until all leases release',
    () async {
      when(
        () => providers.dispose(unload: false),
      ).thenAnswer((_) async => const DisposeRuntimeSucceeded());
      await session.dispose(leaveSharedModelRunning: true);
      verifyInOrder([() => providers.dispose(unload: false), server.dispose]);
    },
  );

  test(
    'an unconfirmed provider release keeps the server alive for retry',
    () async {
      const blocked = DisposeRuntimeFailed(message: 'busy');
      when(providers.dispose).thenAnswer((_) async => blocked);
      expect(await session.dispose(leaveSharedModelRunning: false), blocked);
      verifyNever(server.dispose);
      when(
        providers.dispose,
      ).thenAnswer((_) async => const DisposeRuntimeSucceeded());
      expect(
        await session.dispose(leaveSharedModelRunning: false),
        isA<DisposeRuntimeSucceeded>(),
      );
      verify(server.dispose).called(1);
    },
  );

  test('interactive shutdown releases the model first', () async {
    await session.dispose(leaveSharedModelRunning: false);
    verifyInOrder([providers.dispose, server.dispose]);
  });
}
