import 'package:command_protocol/command_protocol.dart';
import 'package:config_protocol/config_protocol.dart';
import 'package:test/test.dart';

void main() {
  const url = UrlField(label: 'URL', description: 'Endpoint');
  const headers = KeyValueField(
    label: 'Headers',
    description: 'Headers',
    caseSensitive: false,
  );
  const args = OrderedTextField(label: 'Arguments', description: 'One per row');
  final servers = ConfigMapCollection(
    id: 'servers',
    path: const ['mcp', 'servers'],
  );
  final remote = ConfigKey<bool>(
    id: 'remote',
    path: const ['remote'],
    codec: ConfigCodecs.booleans,
    defaultValue: () => false,
    field: const BoolField(label: 'Remote', description: 'Connect over HTTP'),
  );
  final endpoint = ConfigKey<String>(
    id: 'endpoint',
    path: const ['url'],
    codec: ConfigCodecs.strings,
    defaultValue: () => '',
    field: url,
  );
  final argv = ConfigKey<List<String>>(
    id: 'args',
    path: const ['args'],
    codec: ConfigCodecs.stringLists,
    defaultValue: () => const [],
    field: args,
  );

  test('only active transport fields survive saving a draft', () {
    final section = ConfigCollectionSection(
      heading: 'Servers',
      collection: servers,
      entryLabel: 'server',
      addLabel: 'Add',
      addDescription: 'Connect',
      fields: [remote],
      variants: ConfigVariants(remote, {
        true: [endpoint],
        false: [argv],
      }),
      presets: [
        ConfigCreationPreset(
          id: 'http',
          label: 'Remote',
          description: 'HTTP',
          initialField: endpoint,
        ),
      ],
    );
    final local = ConfigEntryDraft(
      values: {
        argv: ['a', 'b'],
      },
    );
    final http = local
        .withValue(remote, true)
        .withValue(endpoint, 'https://host');
    expect(section.id, 'servers');
    expect(section.presets.single.initialField, endpoint);
    expect(section.activeFields(local), [remote, argv]);
    final saved = section.forSave(http);
    expect(saved.hasSameValues(http), isFalse);
    expect(saved.read(argv), isEmpty);
    expect(saved.read(endpoint), 'https://host');
    expect(local.read(argv), ['a', 'b']);
  });
  test('collection paths accept only entries under the same root', () {
    expect(servers.key.defaultValue(), isEmpty);
    expect(servers.entryKey.defaultValue(), isEmpty);
    expect(servers.relativePathOf(servers.address.path), isNull);
    expect(servers.relativePathOf(['mcp', 'other', 'note']), isNull);
    expect(servers.relativePathOf(servers.entry('note').path), ['note']);
  });
  test('URL editing preserves raw input until validation', () {
    for (final value in ['', 'https://example.test/path']) {
      expect(url.adjust(value, 1), value);
      expect(url.parse(url.format(value)), value);
      expect(url.validate(value), isA<Valid>());
    }
    expect(url.validate('/relative'), isA<Invalid>());
  });
  test('headers reject duplicate keys without displaying secrets', () {
    const values = {'X': 'secret'};
    expect(headers.format(values), '1 entry');
    expect(headers.adjust(values, 1), same(values));
    expect(headers.parse('X=val'), isNull);
    expect(headers.validate(values), isA<Valid>());
    for (final invalid in [
      {'X': 'a', 'x': 'b'},
      {' ': 'a'},
      {'k=v': 'a'},
      {'X': 1},
    ]) {
      expect(headers.validate(invalid), isA<Invalid>());
    }
  });
  test('ordered arguments retain duplicates and empty entries', () {
    const values = ['one', '', 'one'];
    expect(args.format(values), '3 items');
    expect(args.adjust(values, 1), same(values));
    expect(args.parse('one'), isNull);
    expect(args.validate(values), isA<Valid>());
  });
  test('a direct command identifies its destination', () {
    const cmd = ConfigEntryCommand(
      'Choose',
      'Choose model',
      CommandOpenRequest('select'),
    );
    expect(cmd.request.commandId, 'select');
  });
  test('save and delete both distinguish stale entries from failed writes', () {
    const outcomes = [
      ConfigEntryMissing(),
      ConfigEntryWriteFailed('disk full'),
    ];
    expect(outcomes, everyElement(isA<ConfigSaveResult>()));
    expect(outcomes, everyElement(isA<ConfigDeleteResult>()));
    const saved = ConfigEntrySaved('notes');
    expect(saved.id, 'notes');
    expect(const ConfigEntryDeleted(), isA<ConfigDeleteResult>());
    expect(ConfigEntryInvalid('bad URL', field: endpoint).field, endpoint);
    expect(const ConfigCommitted(), isA<ConfigCommitResult>());
  });
}
