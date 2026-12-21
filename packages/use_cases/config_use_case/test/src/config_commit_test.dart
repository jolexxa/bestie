import 'dart:io';

import 'package:bestie_config/bestie_config.dart';
import 'package:config_repository/config_repository.dart';
import 'package:config_use_case/config_use_case.dart';
import 'package:mocktail/mocktail.dart';
import 'package:test/test.dart';

class _File extends Mock implements File {}

class _Directory extends Mock implements Directory {}

void main() {
  final theme = ConfigKey<String>(
    id: 'theme',
    path: const ['theme'],
    codec: ConfigCodecs.strings,
    defaultValue: () => 'cow',
    field: const OpaqueField(label: 'Theme', description: 'Theme'),
    effect: ConfigEffect.onCommit,
  ).global;
  final endpoints = ConfigMapCollection(id: 'servers', path: const ['servers']);
  final entry = endpoints.entry('one');
  for (final replace in [false, true]) {
    test(
      'failed ${replace ? 'replacement' : 'write'} keeps both drafts for retry',
      () async {
        final file = _File();
        final directory = _Directory();
        when(() => file.parent).thenReturn(directory);
        when(file.existsSync).thenReturn(true);
        when(() => file.renameSync('settings')).thenReturn(file);
        final store = ConfigDataSource(configFile: 'settings');
        final repo = ConfigRepository(dataSource: store);
        final config = ConfigUseCase(repo);
        addTearDown(config.dispose);
        final notifications = <ConfigChange>[];
        final sub = repo.changes.listen(notifications.add);
        addTearDown(sub.cancel);
        config
          ..beginSession()
          ..update(theme, const ConfigEdit.set('night'));
        final edits = <ConfigAddressBase, ConfigEditBase>{
          entry: const ConfigEdit<ConfigMap>.set({'label': 'test'}),
        };
        IOOverrides.runZoned(() {
          if (replace) {
            when(
              () => file.renameSync('settings'),
            ).thenThrow(const FileSystemException());
          } else {
            when(
              () => file.writeAsStringSync(any(), flush: true),
            ).thenThrow(const FileSystemException());
          }
          expect(repo.commit(edits), ConfigCommitFailed.write);
          expect(config.endSession(), ConfigCommitFailed.write);
          expect(store.user.isEmpty, isTrue);
          expect(config.resolve(theme), 'night');
          expect(repo.resolve(theme), 'cow');
          expect(repo.readMap(endpoints), isEmpty);
          verify(file.deleteSync).called(2);
          when(() => file.renameSync('settings')).thenReturn(file);
          when(
            () => file.writeAsStringSync(any(), flush: true),
          ).thenAnswer((_) {});
          expect(repo.commit(edits), isA<ConfigCommitted>());
          expect(repo.resolve(theme), 'cow');
          expect(config.endSession(), isA<ConfigCommitted>());
        }, createFile: (_) => file);
        await pumpEventQueue();
        expect(store.user.toMap(), {
          'theme': 'night',
          'servers': {
            'one': {'label': 'test'},
          },
        });
        expect(notifications.map((change) => change.keyIds), [
          {entry.key.id},
          {theme.key.id},
        ]);
      },
    );
  }
}
