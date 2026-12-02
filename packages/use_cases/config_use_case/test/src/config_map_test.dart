import 'dart:io';

import 'package:bestie_config/bestie_config.dart';
import 'package:config_repository/config_repository.dart';
import 'package:config_use_case/config_use_case.dart';
import 'package:test/test.dart';

final _endpoints = ConfigMapCollection(
  id: 'provider.endpoints',
  path: const ['endpoints'],
  scope: ConfigScope.path(const ['provider']),
);

final _apiKey = ConfigKey<String>(
  id: 'provider.endpoint.api_key',
  path: const ['apiKey'],
  codec: ConfigCodecs.strings,
  defaultValue: () => '',
  field: const OpaqueField(
    label: 'API key',
    description: 'Bearer token.',
    secret: true,
  ),
  effect: ConfigEffect.onCommit,
);

void main() {
  late Directory tmp;
  late ConfigDataSource store;
  late ConfigUseCase config;

  setUp(() {
    tmp = Directory.systemTemp.createTempSync('bestie_config_map_test_');
    store = ConfigDataSource(configFile: '${tmp.path}/bestie.json')..load();
    config = ConfigUseCase(ConfigRepository(dataSource: store));
  });

  tearDown(() async {
    await config.dispose();
    tmp.deleteSync(recursive: true);
  });

  test('adds, edits, and removes independent entries', () {
    config
      ..setMapEntry(_endpoints, 'alpha', {'apiKey': 'first'})
      ..setMapEntry(_endpoints, 'beta', {'apiKey': 'second'})
      ..setMapEntry(_endpoints, 'alpha', {'apiKey': 'updated'});

    expect(config.readMap(_endpoints), {
      'alpha': {'apiKey': 'updated'},
      'beta': {'apiKey': 'second'},
    });

    config
      ..removeMapEntry(_endpoints, 'alpha')
      ..removeMapEntry(_endpoints, 'missing');
    expect(config.readMap(_endpoints), {
      'beta': {'apiKey': 'second'},
    });
    expect(store.user.read(_endpoints.entry('alpha').path), isNull);
  });

  test('stages entries and scalar fields in one ordinary session', () async {
    final changes = <ConfigChange>[];
    final sub = config.changes.listen(changes.add);
    addTearDown(sub.cancel);
    config
      ..beginSession()
      ..setMapEntry(_endpoints, 'alpha', {'apiKey': 'map-key'})
      ..update(
        _apiKey.at(_endpoints.scopeOf('alpha')),
        const ConfigEdit.set('scalar-key'),
      );

    expect(config.readMap(_endpoints), {
      'alpha': {'apiKey': 'scalar-key'},
    });
    expect(store.user.read(_endpoints.address.path), isNull);

    config.endSession();
    await pumpEventQueue();

    expect(store.user.read(_endpoints.entry('alpha').path), {
      'apiKey': 'scalar-key',
    });
    expect(changes.single.keyIds, {
      'provider.endpoints.entry',
      'provider.endpoint.api_key',
    });
  });

  test('cancelSession keeps live values but does not persist them', () {
    final liveName = ConfigKey<String>(
      id: 'provider.endpoint.display_name',
      path: const ['displayName'],
      codec: ConfigCodecs.strings,
      defaultValue: () => '',
      field: const OpaqueField(label: 'Name', description: 'Display name.'),
    );
    final address = liveName.at(_endpoints.scopeOf('alpha'));
    config
      ..beginSession()
      ..setMapEntry(_endpoints, 'alpha', {'apiKey': 'secret'})
      ..update(address, const ConfigEdit.set('Live name'))
      ..cancelSession();

    expect(config.readMap(_endpoints), {
      'alpha': {'displayName': 'Live name'},
    });
    expect(store.user.read(_endpoints.address.path), isNull);
  });

  test('watchMap follows committed entry edits', () async {
    final values = <ConfigMap>[];
    final sub = config.watchMap(_endpoints).listen(values.add);
    addTearDown(sub.cancel);
    await pumpEventQueue();

    config.setMapEntry(_endpoints, 'alpha', {'apiKey': 'secret'});
    await pumpEventQueue();

    expect(values, hasLength(2));
    expect(values.last, {
      'alpha': {'apiKey': 'secret'},
    });
  });
}
