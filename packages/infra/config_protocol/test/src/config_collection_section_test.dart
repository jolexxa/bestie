import 'package:config_protocol/config_protocol.dart';
import 'package:test/test.dart';

void main() {
  test('sections share a page and each instance has independent fields', () {
    final name = ConfigKey<String>(
      id: 'name',
      path: const ['name'],
      codec: ConfigCodecs.strings,
      defaultValue: () => '',
      field: const OpaqueField(label: 'Name', description: 'Display name'),
    );
    final fields = [name];
    final servers = ConfigCollectionSection(
      heading: 'Servers',
      collection: ConfigMapCollection(
        id: 'servers',
        path: const ['network', 'servers'],
      ),
      entryLabel: 'server',
      addLabel: 'Add server',
      addDescription: 'New connection',
      fields: fields,
      fixedFields: {
        'local': [name.global],
      },
    );
    fields.clear();
    final page = ConfigParamPage(
      id: 'network',
      label: 'Network',
      sections: [
        ConfigSection(heading: 'Host', addresses: [name.global]),
        servers,
      ],
    );
    expect(page.addresses, [name.global]);
    expect(servers.fieldsAt('a').single.path, [
      'network',
      'servers',
      'a',
      'name',
    ]);
    expect(servers.fieldsAt('b').single.path, [
      'network',
      'servers',
      'b',
      'name',
    ]);
    expect(servers.fixedFields['local'], [name.global]);
    expect(servers.presets, isEmpty);
    expect(servers.fields.clear, throwsUnsupportedError);
  });
}
