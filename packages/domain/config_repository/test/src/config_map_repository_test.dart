import 'package:bestie_config/bestie_config.dart';
import 'package:config_repository/config_repository.dart';
import 'package:test/test.dart';

final _endpoints = ConfigMapCollection(
  id: 'provider.endpoints',
  path: const ['endpoints'],
  scope: ConfigScope.path(const ['provider']),
);

void main() {
  late ConfigDataSource store;
  late ConfigRepository repo;

  setUp(() {
    store = ConfigDataSource(configFile: '')..load();
    repo = ConfigRepository(dataSource: store);
  });

  tearDown(() => repo.dispose());

  test('reads an empty collection when none exists', () {
    expect(repo.readMap(_endpoints), isEmpty);
  });

  test('reads persisted entries and overlays draft additions and removals', () {
    store.user.write(_endpoints.entry('alpha').path, {
      'apiKey': 'persisted',
    });
    store.user.write(_endpoints.entry('beta').path, {'apiKey': 'local'});

    final view = repo.view(
      edits: {
        _endpoints.entry('alpha'): const ConfigEdit.set({
          'apiKey': 'draft',
        }),
        _endpoints.entry('beta'): const ConfigEdit<ConfigMap>.clear(),
        _endpoints.entry('work'): const ConfigEdit.set({'apiKey': 'work'}),
      },
    );

    expect(view.readMap(_endpoints), {
      'alpha': {'apiKey': 'draft'},
      'work': {'apiKey': 'work'},
    });
  });

  test('ignores edits outside the collection and at its root', () {
    final view = repo.view(
      edits: {
        _endpoints.address: const ConfigEdit.set({
          'ignored': <String, Object?>{},
        }),
        ConfigKey<ConfigMap>(
          id: 'other',
          path: const ['other'],
          codec: ConfigCodecs.maps,
          defaultValue: () => <String, Object?>{},
          field: const MapField(label: 'Other', description: 'Other.'),
        ).global: const ConfigEdit.set({
          'ignored': <String, Object?>{},
        }),
      },
    );

    expect(view.readMap(_endpoints), isEmpty);
  });

  test('watchMap emits only distinct collection changes', () async {
    final values = <ConfigMap>[];
    final sub = repo.watchMap(_endpoints).listen(values.add);
    addTearDown(sub.cancel);
    await pumpEventQueue();

    repo
      ..commit({
        _endpoints.entry('alpha'): const ConfigEdit.set({
          'apiKey': 'first',
        }),
      })
      ..commit({
        _endpoints.entry('alpha'): const ConfigEdit.set({
          'apiKey': 'first',
        }),
      });
    await pumpEventQueue();

    expect(values, [
      <String, Object?>{},
      <String, Object?>{
        'alpha': <String, Object?>{'apiKey': 'first'},
      },
    ]);
  });

  test('readMap returns defensive copies', () {
    store.user.write(_endpoints.entry('alpha').path, {
      'apiKey': 'persisted',
    });

    final read = repo.readMap(_endpoints);
    (read['alpha']! as ConfigMap)['apiKey'] = 'changed';

    expect(repo.resolve(_endpoints.entry('alpha'))['apiKey'], 'persisted');
  });
}
