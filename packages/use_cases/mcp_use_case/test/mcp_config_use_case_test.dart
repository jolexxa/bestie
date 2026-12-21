import 'dart:async';

import 'package:config_repository/config_repository.dart';
import 'package:mcp_repository/mcp_repository.dart';
import 'package:mcp_use_case/mcp_use_case.dart';
import 'package:mocktail/mocktail.dart';
import 'package:test/test.dart';

class _Config extends Mock implements ConfigRepository {}

void main() {
  final keys = McpConfigKeys();
  late _Config config;
  late StreamController<ConfigMap> changes;
  late ConfigMap saved;
  const local = {
    'enabled': true,
    'transport': 'stdio',
    'command': 'notes',
    'args': [' a ', '', ' a '],
    'env': {'API_KEY': 'SOURCE'},
  };
  const remote = {
    'enabled': true,
    'transport': 'http',
    'url': 'https://example.org/mcp',
    'headers': {'Authorization': 'HEADER'},
  };
  setUp(() {
    saved = {'notes': local, 'remote': remote};
    changes = StreamController<ConfigMap>.broadcast(sync: true);
    config = _Config();
    when(() => config.readMap(keys.servers)).thenAnswer((_) => saved);
    when(() => config.watchMap(keys.servers)).thenAnswer((_) => changes.stream);
    addTearDown(() async {
      expect(changes.hasListener, isFalse);
      await changes.close();
    });
  });
  McpConfigUseCase editor() {
    final useCase = McpConfigUseCase(config, keys);
    addTearDown(useCase.dispose);
    return useCase;
  }

  test('new servers default to an empty local launch', () {
    expect(keys.transport.defaultValue(), McpKind.stdio);
    expect(keys.transport.field.parse('Streamable HTTP'), McpKind.http);
    expect(keys.command.defaultValue(), isEmpty);
    expect(keys.args.defaultValue(), isEmpty);
    expect(keys.httpUrl.defaultValue(), isEmpty);
    expect(keys.httpHeaders.defaultValue(), isEmpty);
  });

  test(
    'server roster publishes editable entries with a restart warning',
    () async {
      final useCase = editor();
      expect(useCase.collectionId, 'mcp.servers');
      final next = useCase.rosterStream.first;
      changes.add({'added': local});
      final roster = await next;
      final row = roster.entry('added')!;
      expect(row.displayName, 'added');
      expect(row.command, isNull);
      expect(roster.deletionWarning('added'), contains('restart'));
    },
  );

  test('resolves enabled references once without placing secrets on rows', () {
    saved.addAll({
      'off': {...local, 'enabled': false},
      'other': {...remote, 'transport': 'sse'},
      'bad': {...remote, 'url': 'file:///tmp'},
      'badArgs': {
        ...local,
        'args': [42],
      },
      'missing': {
        ...local,
        'env': {'X': 'ABSENT'},
      },
      'malformed': 42,
    });
    final useCase = editor();
    final launch = useCase.launch({
      'SOURCE': 'sensitive',
      'HEADER': 'Bearer private',
    });
    expect(launch.servers.map((s) => s.name), ['notes', 'remote', 'other']);
    final child = launch.servers.first.transport as McpStdio;
    expect(child.environment, {'API_KEY': 'sensitive'});
    expect(child.args, [' a ', '', ' a ']);
    expect((launch.servers.last.transport as McpSse).headers, {
      'Authorization': 'Bearer private',
    });
    expect(launch.failures.keys, ['bad', 'badArgs', 'missing', 'malformed']);
    useCase.recordStartup({...launch.failures, 'notes': const McpAdmitted(2)});
    expect(useCase.roster.entry('missing')!.subtitle, contains('ABSENT'));
    expect(useCase.roster.entry('notes')!.subtitle, contains('2 tools'));
    for (final row in useCase.roster.entries) {
      expect(row.subtitle, isNot(matches('private|sensitive|example|API_KEY')));
    }
    verifyNever(() => config.commit(any()));
  });

  test('new entries are disabled and persist only the selected variant', () {
    final useCase = editor();
    final draft = useCase
        .createDraft()
        .withValue(keys.name, 'new')
        .withValue(keys.command, 'notes')
        .withValue(keys.env, {'A': 'B'})
        .withValue(keys.httpHeaders, {'X': 'OLD'})
        .withValue(keys.transport, McpKind.sse)
        .withValue(keys.sseUrl, 'https://example.org/events')
        .withValue(keys.sseHeaders, {'X': 'NEW'});
    expect(keys.section.review!(draft), isNull);
    when(() => config.commit(any())).thenReturn(const ConfigCommitted());
    expect(useCase.saveDraft(draft), isA<ConfigEntrySaved>());
    final edits =
        verify(() => config.commit(captureAny())).captured.single
            as ConfigEdits;
    expect(edits.keys.single.path, ['mcp', 'servers', 'new']);
    expect((edits.values.single as SetConfigValue).value, {
      'enabled': false,
      'transport': 'sse',
      'url': 'https://example.org/events',
      'headers': {'X': 'NEW'},
    });
  });

  test('review preserves argv and references can be edited offline', () {
    final useCase = editor();
    final draft = useCase.loadDraft('notes')!;
    expect(keys.section.review!(draft), '["notes"," a ",""," a "]');
    expect(keys.section.activeFields(draft), isNot(contains(keys.name)));
    expect(
      useCase.saveDraft(draft.withValue(keys.env, {'X': 'bad value'})),
      isA<ConfigEntryInvalid>(),
    );
    expect(
      useCase.saveDraft(useCase.createDraft().withValue(keys.name, 'notes')),
      isA<ConfigEntryInvalid>(),
    );
    verifyNever(() => config.commit(any()));
    when(() => config.commit(any())).thenReturn(ConfigCommitFailed.write);
    expect(useCase.saveDraft(draft), isA<ConfigEntryWriteFailed>());
    expect(useCase.deleteEntry('notes'), isA<ConfigEntryWriteFailed>());
    expect(useCase.deleteEntry('gone'), isA<ConfigEntryMissing>());
    expect(useCase.loadDraft('gone'), isNull);
  });

  test(
    'changes and deletion leave the startup snapshot intact until restart',
    () {
      final useCase = editor()..recordStartup({'notes': const McpAdmitted(1)});
      for (final next in [
        {...local, 'command': 'different'},
        {...local, 'enabled': false},
        null,
      ]) {
        changes.add({'notes': ?next, 'new': remote});
        final row = useCase.roster.entry('notes')!;
        expect(row.subtitle, contains('Restart required'));
        expect(row.subtitle, contains('Active'));
        expect(row.editable, next != null);
        expect(
          useCase.roster.entry('new')!.subtitle,
          contains('Restart required'),
        );
      }
      changes.add(saved);
      expect(
        useCase.roster.entry('notes')!.subtitle,
        isNot(contains('Restart')),
      );
      expect(useCase.roster.entry('new'), isNull);
    },
  );
}
