import 'package:bestie/src/app/provider_session_use_case.dart';
import 'package:built_in_server_repository/built_in_server_repository.dart';
import 'package:built_in_server_use_case/built_in_server_use_case.dart';
import 'package:config_repository/testing.dart';
import 'package:mocktail/mocktail.dart';
import 'package:provider_protocol/provider_protocol.dart';
import 'package:provider_repository/provider_repository.dart';
import 'package:provider_use_case/provider_use_case.dart';
import 'package:test/test.dart';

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
  late ProviderSessionUseCase session;
  final keys = ProviderConfigKeys.defaults();
  final config = FakeConfigRepository();
  final settings = keys.readSettings(config, modelOverride: model.qualified);

  setUp(() {
    providers = _Providers();
    server = _Server();
    session = ProviderSessionUseCase(
      config: config,
      keys: keys,
      serverKeys: BuiltInServerConfigKeys.defaults(),
      providers: providers,
      server: server,
    );
    when(providers.dispose).thenAnswer((_) async {});
    when(server.dispose).thenAnswer((_) async {});
    when(() => providers.statusStream).thenAnswer((_) => Stream.value(failed));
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

  test('disconnects before model release for shared inference', () async {
    await session.dispose(leaveSharedModelRunning: true);
    verifyInOrder([server.dispose, providers.dispose]);
  });

  test('interactive shutdown releases the model first', () async {
    await session.dispose(leaveSharedModelRunning: false);
    verifyInOrder([providers.dispose, server.dispose]);
  });
}
