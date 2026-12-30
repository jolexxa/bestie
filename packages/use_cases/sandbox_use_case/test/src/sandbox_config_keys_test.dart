import 'package:config_protocol/config_protocol.dart';
import 'package:sandbox/sandbox.dart';
import 'package:sandbox_use_case/sandbox_use_case.dart';
import 'package:test/test.dart';

void main() {
  final keys = SandboxConfigKeys.defaults();

  test('keys default to confined, and unrestricted network', () {
    expect(keys.sandboxAgentShell.defaultValue(), isTrue);
    expect(keys.sandboxNetworkTier.defaultValue(), NetworkTier.all);
    expect(keys.sandboxWriteGrants.defaultValue(), isEmpty);
  });

  test('shows the switches as toggles and the tier as a choice', () {
    expect(keys.sandboxAgentShell.field, isA<BoolField>());
    expect(keys.sandboxNetworkTier.field, isA<EnumField<NetworkTier>>());
    expect(keys.sandboxWriteGrants.field, isA<ListField>());
  });

  test('read grants retain kind and ignore malformed entries', () {
    final codec = keys.sandboxReadGrants.codec;
    const valid = [
      {'path': '/one', 'kind': 'file'},
      {'path': '/tree', 'kind': 'directory'},
    ];
    expect(
      codec.encode(
        codec.decode([
          ...valid,
          '/unsafe',
          {'path': '/two', 'kind': 'other'},
          {'path': '', 'kind': 'directory'},
        ]),
      ),
      valid,
    );
    expect(codec.decode(false), isNull);
    expect(keys.sandboxReadGrants.defaultValue(), isEmpty);
  });

  test('names every network tier for the overlay', () {
    final field = keys.sandboxNetworkTier.field as EnumField<NetworkTier>;

    expect(field.options(), NetworkTier.values);
    expect(field.optionLabel(NetworkTier.all), 'Unrestricted');
    expect(field.optionLabel(NetworkTier.local), 'Loopback only');
    expect(field.optionLabel(NetworkTier.none), 'No network');
  });

  test('keeps the network tier by name', () {
    final codec = keys.sandboxNetworkTier.codec;

    expect(codec.encode(NetworkTier.local), 'local');
    expect(codec.decode('none'), NetworkTier.none);
  });
}
