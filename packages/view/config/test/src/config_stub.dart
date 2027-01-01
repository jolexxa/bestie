import 'dart:async';

import 'package:bestie_config/bestie_config.dart';
import 'package:config_repository/config_repository.dart';
import 'package:config_use_case/config_use_case.dart';
import 'package:fireworks_use_case/fireworks_use_case.dart';
import 'package:mocktail/mocktail.dart';
import 'package:openrouter_use_case/openrouter_use_case.dart';
import 'package:provider_use_case/provider_use_case.dart';
import 'package:rxdart/rxdart.dart';
import 'package:test/test.dart';
import 'package:tool_protocol/tool_protocol.dart';

const imageTool = ToolDefinition(
  name: 'view_image',
  description: 'View an image',
  parameters: {},
  onProgress: '',
  onSuccess: '',
  onError: '',
);

BehaviorSubject<ToolDefinitions> toolUpdates([
  List<ToolDefinition> tools = const [],
]) {
  final updates = BehaviorSubject.seeded(ToolDefinitions(tools));
  addTearDown(updates.close);
  return updates;
}

class MockConfigUseCase extends Mock implements ConfigUseCase {
  MockConfigUseCase() {
    when(endSession).thenReturn(const ConfigCommitted());
  }
}

final class MockProviderUseCase extends Mock implements ProviderUseCase {}

final providerKeys = ProviderConfigKeys.defaults();
final ConfigCollectionSection accounts = providerKeys.accounts(
  openRouter: OpenRouterConfigKeys.defaults().apiKey.global,
  fireworks: FireworksConfigKeys.defaults().apiKey.global,
);
final providersPage = ConfigParamPage(
  id: 'providers',
  label: 'Providers',
  sections: [accounts],
);

ConfigEntryDraft endpointDraft({
  String? id,
  String? presetId,
  String baseUrl = '',
  String apiKey = '',
}) => ConfigEntryDraft(
  id: id,
  presetId: presetId,
  values: {
    providerKeys.endpoints.baseUrl: baseUrl,
    providerKeys.endpoints.apiKey: apiKey,
  },
);

MockProviderUseCase mockProviders([ProviderConfigSnapshot? snapshot]) {
  final providers = MockProviderUseCase();
  final current = snapshot ?? const ProviderConfigSnapshot([]);
  when(() => providers.roster).thenReturn(current);
  when(
    () => providers.rosterStream,
  ).thenAnswer((_) => Stream.value(current));
  for (final preset in openAiEndpointPresets) {
    when(() => providers.createDraft(presetId: preset.id)).thenAnswer(
      (_) => endpointDraft(presetId: preset.id, baseUrl: preset.baseUrl ?? ''),
    );
  }
  return providers;
}

final _fallbackKey = ConfigKey<int>(
  id: 'fallback',
  path: const ['fallback'],
  codec: ConfigCodecs.integers,
  defaultValue: () => 0,
  field: const OpaqueField<int>(label: 'Fallback', description: 'unused'),
);

/// Lets `any()` stand in for an address or an edit.
void registerConfigFallbacks() {
  registerFallbackValue(_fallbackKey.global);
  registerFallbackValue(ConfigEntryDraft());
  registerFallbackValue(
    ConfigMapCollection(id: 'fallback.map', path: const ['fallback', 'map']),
  );
  registerFallbackValue(const ConfigEditBase.clear());
}

/// An edit that sets [value].
Matcher setsTo(Object? value) => isA<SetConfigValue<Object?>>().having(
  (edit) => edit.value,
  'value',
  value,
);

/// A [MockConfigUseCase] that reads each address from [values], else from
/// its key's default, and keeps what [ConfigUseCase.updateBase] sets or
/// clears so later reads see it. Typed text is taken as is.
final class StubbedConfig {
  StubbedConfig([Map<ConfigAddressBase, Object?> values = const {}])
    : values = {...values} {
    when(() => useCase.changes).thenAnswer((_) => changes.stream);
    when(
      () => useCase.resolveBase(any()),
    ).thenAnswer((invocation) => _valueAt(_addressOf(invocation)));
    when(() => useCase.inspectBase(any())).thenAnswer((invocation) {
      final address = _addressOf(invocation);
      return Resolved<Object?>(
        value: _valueAt(address),
        source: this.values.containsKey(address) ? address : null,
      );
    });
    when(
      () => useCase.isExplicitBase(any()),
    ).thenAnswer(
      (invocation) => this.values.containsKey(_addressOf(invocation)),
    );
    when(() => useCase.updateBase(any(), any())).thenAnswer((invocation) {
      final address = _addressOf(invocation);
      switch (invocation.positionalArguments[1] as ConfigEditBase) {
        case SetConfigValue(:final value):
          this.values[address] = value;
        case ClearConfigValue():
          this.values.remove(address);
      }
    });
    when(
      () => useCase.applyText(any(), any()),
    ).thenReturn(const ConfigTextApplied());
  }

  final useCase = MockConfigUseCase();
  final Map<ConfigAddressBase, Object?> values;

  /// Announces config changes to whoever listens to the use case.
  final changes = StreamController<ConfigChange>.broadcast();

  Future<void> dispose() => changes.close();

  Object? _valueAt(ConfigAddressBase address) => values.containsKey(address)
      ? values[address]
      : address.key.defaultObjectValue();

  static ConfigAddressBase _addressOf(Invocation invocation) =>
      invocation.positionalArguments.first as ConfigAddressBase;
}

/// A mocked config boundary backed by real scoped-map resolution and an
/// in-memory session. The empty config-file path disables persistence.
final class SessionConfigStub {
  factory SessionConfigStub() {
    final store = ConfigDataSource(configFile: '')..load();
    return SessionConfigStub._(store, ConfigRepository(dataSource: store));
  }

  SessionConfigStub._(this.store, this.repository) {
    when(() => useCase.changes).thenAnswer((_) => repository.changes);
    when(() => useCase.readMap(any())).thenAnswer((invocation) {
      final collection =
          invocation.positionalArguments.single as ConfigMapCollection;
      return (_session ?? repository).readMap(collection);
    });
    when(() => useCase.resolveBase(any())).thenAnswer(
      (invocation) => _view.resolveBase(_addressOf(invocation)),
    );
    when(() => useCase.inspectBase(any())).thenAnswer(
      (invocation) => _view.inspectBase(_addressOf(invocation)),
    );
    when(() => useCase.isExplicitBase(any())).thenAnswer(
      (invocation) => _view.isExplicitBase(_addressOf(invocation)),
    );
    when(() => useCase.updateBase(any(), any())).thenAnswer((invocation) {
      _updateBase(
        _addressOf(invocation),
        invocation.positionalArguments[1] as ConfigEditBase,
      );
    });
    when(() => useCase.applyText(any(), any())).thenAnswer((invocation) {
      final address = _addressOf(invocation);
      final text = invocation.positionalArguments[1] as String;
      final parsed = address.key.field.parseValue(text);
      if (parsed == null) return const ConfigTextRejected('Invalid value');
      final validation = address.key.field.validateValue(parsed);
      if (validation is Invalid) return ConfigTextRejected(validation.message);
      _updateBase(address, ConfigEditBase.set(parsed));
      return const ConfigTextApplied();
    });
    when(useCase.beginSession).thenAnswer((_) {
      _session ??= _StubConfigSession(repository);
    });
    when(useCase.endSession).thenAnswer((_) {
      _session?.commit();
      _session = null;
      return const ConfigCommitted();
    });
    when(() => useCase.setMapEntry(any(), any(), any())).thenAnswer((
      invocation,
    ) {
      _updateBase(
        (invocation.positionalArguments[0] as ConfigMapCollection).entry(
          invocation.positionalArguments[1] as String,
        ),
        ConfigEditBase.set(invocation.positionalArguments[2]),
      );
    });
    when(() => useCase.removeMapEntry(any(), any())).thenAnswer((invocation) {
      _updateBase(
        (invocation.positionalArguments[0] as ConfigMapCollection).entry(
          invocation.positionalArguments[1] as String,
        ),
        const ConfigEditBase.clear(),
      );
    });
  }

  final ConfigDataSource store;
  final ConfigRepository repository;
  final useCase = MockConfigUseCase();
  _StubConfigSession? _session;

  ConfigView get _view => _session ?? repository;

  void _updateBase(ConfigAddressBase address, ConfigEditBase edit) {
    final active = _session;
    if (active != null) {
      active.updateBase(address, edit);
      return;
    }
    repository.commit({address: edit});
  }

  ConfigMap readMap(ConfigMapCollection collection) =>
      _view.readMap(collection);

  static ConfigAddressBase _addressOf(Invocation invocation) =>
      invocation.positionalArguments.first as ConfigAddressBase;

  Future<void> dispose() => repository.dispose();
}

final class _StubConfigSession implements ConfigView {
  _StubConfigSession(this.repository);

  final ConfigRepository repository;
  final ConfigEdits edits = {};

  ConfigView get view => repository.view(edits: edits);

  void commit() {
    repository.commit(edits);
    edits.clear();
  }

  @override
  Object? resolveBase(ConfigAddressBase address) => view.resolveBase(address);

  @override
  Resolved<Object?> inspectBase(ConfigAddressBase address) =>
      view.inspectBase(address);

  @override
  Resolved<T> inspect<T>(ConfigAddress<T> address) => view.inspect(address);

  @override
  T resolve<T>(ConfigAddress<T> address) => view.resolve(address);

  @override
  ConfigMap readMap(ConfigMapCollection collection) => view.readMap(collection);

  @override
  bool isExplicitBase(ConfigAddressBase address) =>
      view.isExplicitBase(address);

  @override
  bool isExplicit<T>(ConfigAddress<T> address) => view.isExplicit(address);

  @override
  bool definesBase(ConfigAddressBase address) => view.definesBase(address);

  @override
  bool defines<T>(ConfigAddress<T> address) => view.defines(address);

  void updateBase(ConfigAddressBase address, ConfigEditBase edit) {
    edits[address] = edit;
  }
}
