import 'dart:io';

import 'package:bestie_config/bestie_config.dart';
import 'package:config_repository/config_repository.dart';
import 'package:provider_protocol/provider_protocol.dart';
import 'package:provider_use_case/provider_use_case.dart';
import 'package:provider_use_case/src/open_ai_endpoint_migration.dart';
import 'package:test/test.dart';

void main() {
  group('OpenAiEndpointConfig', () {
    final keys = OpenAiEndpointConfig();

    test('uses reusable entry keys at independent endpoint scopes', () {
      final alpha = keys.collection.scopeOf('alpha');
      final beta = keys.collection.scopeOf('beta');

      expect(keys.collection.address.path, ['provider', 'endpoints']);
      expect(keys.baseUrl.at(alpha).path, [
        'provider',
        'endpoints',
        'alpha',
        'baseUrl',
      ]);
      expect(keys.apiKey.at(beta).path, [
        'provider',
        'endpoints',
        'beta',
        'apiKey',
      ]);
      expect(keys.apiKey.at(alpha).key.id, keys.apiKey.at(beta).key.id);
      expect(keys.apiKey.at(alpha), isNot(keys.apiKey.at(beta)));
      expect(keys.apiKey.field.secret, isTrue);
      expect(keys.fields, [
        keys.displayName,
        keys.baseUrl,
        keys.apiKey,
        keys.contextWindow,
      ]);
    });

    test('decodes arbitrary instances without sharing their values', () {
      final definitions = keys.decode({
        'alpha': {
          'displayName': ' Alpha ',
          'baseUrl': ' http://localhost:8080/v1 ',
          'apiKey': ' first ',
          'contextWindow': 8192,
        },
        'beta': {
          'displayName': 'Beta',
          'baseUrl': 'https://example.test/v1',
          'apiKey': ' ',
          'contextWindow': 131072,
        },
      }).toList();

      expect(definitions, [
        OpenAiEndpointDefinition(
          id: 'alpha',
          displayName: 'Alpha',
          baseUrl: Uri.parse('http://localhost:8080/v1'),
          apiKey: 'first',
          contextWindow: 8192,
        ),
        OpenAiEndpointDefinition(
          id: 'beta',
          displayName: 'Beta',
          baseUrl: Uri.parse('https://example.test/v1'),
          contextWindow: 131072,
        ),
      ]);
    });

    test('falls back per field and skips entries that are not objects', () {
      final definitions = keys.decode({
        'alpha': {'baseUrl': 'not a url', 'contextWindow': -1},
        'invalid:id': {'baseUrl': 'http://localhost:8080/v1'},
        'ignored': 'not an object',
      }).toList();

      expect(definitions.single.id, 'alpha');
      expect(definitions.single.displayName, 'Custom endpoint');
      expect(definitions.single.baseUrl, isNull);
      expect(
        definitions.single.contextWindow,
        OpenAiEndpointDefinition.defaultContextWindow,
      );
    });

    test('validates URLs while allowing an unset endpoint', () {
      expect(keys.baseUrl.field.validate(''), isA<Valid>());
      expect(
        keys.baseUrl.field.validate('http://localhost:8080/v1'),
        isA<Valid>(),
      );
      expect(keys.baseUrl.field.validate('/v1'), isA<Invalid>());
      expect(keys.baseUrl.field.validate('not a url'), isA<Invalid>());
    });
  });

  group('OpenAiEndpointPreset', () {
    test(
      'offers hosted presets and a generic template without credentials',
      () {
        expect(openAiEndpointPresets, [
          OpenAiEndpointPreset.custom,
          OpenAiEndpointPreset.neuralWatt,
          OpenAiEndpointPreset.charmHyper,
          OpenAiEndpointPreset.synthetic,
          OpenAiEndpointPreset.openCode,
        ]);
        expect(OpenAiEndpointPreset.custom.entry(), {
          'displayName': 'Custom endpoint',
          'contextWindow': 32768,
        });
        final expectedUrls = {
          OpenAiEndpointPreset.neuralWatt: 'https://api.neuralwatt.com/v1',
          OpenAiEndpointPreset.charmHyper: 'https://hyper.charm.land/v1',
          OpenAiEndpointPreset.synthetic: 'https://api.synthetic.new/v1',
          OpenAiEndpointPreset.openCode:
              'https://opencode.ai/inference/openai/v1',
        };
        for (final MapEntry(key: preset, value: url) in expectedUrls.entries) {
          expect(preset.entry(), {
            'displayName': preset.displayName,
            'baseUrl': url,
            'contextWindow': 32768,
          });
          expect(preset.entry(), isNot(contains('apiKey')));
        }
      },
    );

    test('finds the first free preset id without changing existing ids', () {
      const preset = OpenAiEndpointPreset.neuralWatt;

      expect(preset.availableId(['other']), 'neuralwatt');
      expect(
        preset.availableId(['neuralwatt', 'neuralwatt-2', 'neuralwatt-4']),
        'neuralwatt-3',
      );
    });
  });

  group('legacy endpoint migration', () {
    late Directory tmp;
    late ConfigDataSource store;
    late ConfigRepository config;
    final endpoints = OpenAiEndpointConfig();

    setUp(() {
      tmp = Directory.systemTemp.createTempSync('bestie_endpoint_migration_');
      store = ConfigDataSource(configFile: '${tmp.path}/bestie.json')..load();
      config = ConfigRepository(dataSource: store);
    });

    tearDown(() async {
      await config.dispose();
      tmp.deleteSync(recursive: true);
    });

    test('imports the old generic provider in one edit set', () {
      store.user
        ..write(
          ['provider', 'custom'],
          {
            'baseUrl': 'http://localhost:8080/v1',
            'apiKey': 'local',
            'contextWindow': 8192,
          },
        )
        ..write(['provider', 'model'], 'custom:model');

      final edits = openAiEndpointMigration(
        config: config,
        endpoints: endpoints,
      );
      config.commit(edits);

      expect(config.readMap(endpoints.collection), {
        'custom': {
          'displayName': 'Custom endpoint',
          'contextWindow': 8192,
          'baseUrl': 'http://localhost:8080/v1',
          'apiKey': 'local',
        },
      });
      expect(store.user.read(['provider', 'custom']), isNull);
      expect(store.user.read(['provider', 'model']), 'custom:model');
      expect(
        openAiEndpointMigration(config: config, endpoints: endpoints),
        isEmpty,
      );
    });

    test('merges legacy fields into an existing instance', () {
      store.user
        ..write(['provider', 'custom', 'baseUrl'], 'http://old.test/v1')
        ..write(
          ['provider', 'endpoints', 'custom'],
          {
            'displayName': 'Kept',
            'baseUrl': 'http://new.test/v1',
            'apiKey': 'new',
          },
        );

      config.commit(
        openAiEndpointMigration(config: config, endpoints: endpoints),
      );

      expect(config.readMap(endpoints.collection), {
        'custom': {
          'displayName': 'Kept',
          'baseUrl': 'http://old.test/v1',
          'apiKey': 'new',
        },
      });
      expect(store.user.read(['provider', 'custom']), isNull);
    });

    test('translates a legacy scalar edit after whole-map migration', () {
      store.user.write(
        ['provider', 'custom'],
        {
          'baseUrl': 'http://old.test/v1',
          'apiKey': 'old-key',
        },
      );
      config.commit(
        openAiEndpointMigration(config: config, endpoints: endpoints),
      );
      final legacy = ConfigKey<String>(
        id: 'provider.custom.base_url',
        path: const ['provider', 'custom', 'baseUrl'],
        codec: ConfigCodecs.strings,
        defaultValue: () => '',
        field: const OpaqueField(label: 'Legacy', description: 'Legacy.'),
      );
      config.commit({
        legacy.global: const ConfigEdit.set('http://localhost:8080/v1'),
      });
      final change = ConfigChange([legacy.global]);

      final edits = openAiEndpointLegacyEdits(
        change: change,
        config: config,
        endpoints: endpoints,
      );
      config.commit(edits);

      expect(config.readMap(endpoints.collection), {
        'custom': {
          'displayName': 'Custom endpoint',
          'contextWindow': 32768,
          'baseUrl': 'http://localhost:8080/v1',
          'apiKey': 'old-key',
        },
      });
      expect(store.user.read(['provider', 'custom']), isNull);
    });

    test('ignores a stale legacy cleanup notification', () {
      final legacy = ConfigKey<String>(
        id: 'provider.custom.base_url',
        path: const ['provider', 'custom', 'baseUrl'],
        codec: ConfigCodecs.strings,
        defaultValue: () => '',
        field: const OpaqueField(label: 'Legacy', description: 'Legacy.'),
      );

      expect(
        openAiEndpointLegacyEdits(
          change: ConfigChange([legacy.global]),
          config: config,
          endpoints: endpoints,
        ),
        isEmpty,
      );
    });

    test('leaves an empty legacy object alone', () {
      expect(
        openAiEndpointMigration(config: config, endpoints: endpoints),
        isEmpty,
      );
      expect(store.user.read(['provider', 'custom']), isNull);
    });
  });
}
