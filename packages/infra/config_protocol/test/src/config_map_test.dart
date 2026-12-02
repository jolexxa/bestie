import 'package:config_protocol/config_protocol.dart';
import 'package:test/test.dart';

final _endpoints = ConfigMapCollection(
  id: 'provider.endpoints',
  path: const ['endpoints'],
  scope: ConfigScope.path(const ['provider']),
  label: 'Endpoints',
);

void main() {
  test('collection and entry addresses use ordinary config paths', () {
    expect(_endpoints.address.path, ['provider', 'endpoints']);
    expect(_endpoints.entry('alpha').path, [
      'provider',
      'endpoints',
      'alpha',
    ]);
    expect(
      _endpoints.entry('alpha').key.id,
      'provider.endpoints.entry',
    );
    expect(_endpoints.scopeOf('alpha').path, [
      'provider',
      'endpoints',
      'alpha',
    ]);
    expect(_endpoints.entry('alpha'), _endpoints.entry('alpha'));
  });

  test('map field presents a collection without free-form JSON editing', () {
    final field = _endpoints.key.field;
    expect(field.customEditable, isFalse);
    expect(field.formatValue(const {'one': <String, Object?>{}}), '1 entries');
    expect(field.parseValue('{}'), isNull);
    expect(field.adjustValue(const <String, Object?>{}, 1), isEmpty);
    expect(field.validateValue(const <String, Object?>{}), isA<Valid>());
  });

  test('copies nested maps and lists', () {
    final source = <String, Object?>{
      'entry': <String, Object?>{
        'headers': <String, Object?>{'X-Test': 'one'},
        'models': <Object?>[
          <String, Object?>{'id': 'first'},
        ],
      },
    };

    final copied = copyConfigMap(source);
    final entry = copied['entry']! as ConfigMap;
    (entry['headers']! as ConfigMap)['X-Test'] = 'two';
    ((entry['models']! as List<Object?>).first! as ConfigMap)['id'] = 'other';

    expect(
      ((source['entry']! as ConfigMap)['headers']! as ConfigMap)['X-Test'],
      'one',
    );
    expect(
      (((source['entry']! as ConfigMap)['models']! as List<Object?>).first!
          as ConfigMap)['id'],
      'first',
    );
  });

  test('compares nested values structurally', () {
    const left = <String, Object?>{
      'one': <String, Object?>{
        'values': <Object?>[1, true, 'three'],
      },
    };
    const same = <String, Object?>{
      'one': <String, Object?>{
        'values': <Object?>[1, true, 'three'],
      },
    };
    const different = <String, Object?>{
      'one': <String, Object?>{
        'values': <Object?>[1, false, 'three'],
      },
    };

    expect(configMapsEqual(left, same), isTrue);
    expect(configMapsEqual(left, different), isFalse);
    expect(configMapsEqual(left, null), isFalse);
    expect(configMapsEqual(null, null), isTrue);
  });
}
