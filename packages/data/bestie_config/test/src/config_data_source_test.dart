import 'dart:convert';
import 'dart:io';

import 'package:bestie_config/bestie_config.dart';
import 'package:config_protocol/config_protocol.dart';
import 'package:mocktail/mocktail.dart';
import 'package:test/test.dart';

class _File extends Mock implements File {}

class _Directory extends Mock implements Directory {}

void main() {
  group('ConfigDataSource', () {
    late Directory tmp;
    late File configFile;

    setUp(() {
      tmp = Directory.systemTemp.createTempSync(
        'bestie_config_data_source_test_',
      );
      configFile = File('${tmp.path}/bestie.json');
    });

    tearDown(() {
      if (tmp.existsSync()) tmp.deleteSync(recursive: true);
    });

    test(
      'read-only startup preserves valid and malformed files',
      () {
        const original = '{"legacy": true}';
        configFile.writeAsStringSync(original);
        final store = ConfigDataSource(
          configFile: configFile.path,
          readOnly: true,
        );
        expect(store.load(), isA<ConfigLoaded>());
        expect(store.persist(ConfigLayer()), ConfigCommitFailed.readOnly);
        expect(store.user.read(['legacy']), isTrue);
        expect(configFile.readAsStringSync(), original);
        configFile.writeAsStringSync('{');
        expect(store.load, throwsFormatException);
        expect(configFile.readAsStringSync(), '{');
      },
    );

    test('starts fresh when the file is missing', () {
      final store = ConfigDataSource(configFile: configFile.path);

      expect(store.load(), isA<ConfigStartedFresh>());
      expect(store.user.isEmpty, isTrue);
    });

    test('starts fresh when the file is empty', () {
      configFile.writeAsStringSync('  \n');
      final store = ConfigDataSource(configFile: configFile.path);

      expect(store.load(), isA<ConfigStartedFresh>());
      expect(store.user.isEmpty, isTrue);
    });

    test('loads an existing JSON object into the user layer', () {
      configFile.writeAsStringSync(
        jsonEncode({
          'runtime': {'primaryContextCap': 8192},
        }),
      );
      final store = ConfigDataSource(configFile: configFile.path);

      expect(store.load(), isA<ConfigLoaded>());
      expect(store.user.read(['runtime', 'primaryContextCap']), 8192);
    });

    test('persists with a temp-file rename and creates parent dirs', () {
      final nested = File('${tmp.path}/nested/bestie.json');
      ConfigDataSource(configFile: nested.path)
        ..load()
        ..persist(ConfigLayer()..write(['app', 'themeEffects'], false));

      expect(nested.existsSync(), isTrue);
      expect(File('${nested.path}.tmp').existsSync(), isFalse);
      expect(jsonDecode(nested.readAsStringSync()), {
        'app': {'themeEffects': false},
      });
    });

    test('failed publication leaves settings and user data unchanged', () {
      final store = ConfigDataSource(configFile: configFile.path);
      configFile.writeAsStringSync('{"theme":"old"}');
      store.load();
      final blocked = Directory('${configFile.path}.tmp')..createSync();
      final candidate = ConfigLayer()..write(['theme'], 'new');
      expect(store.persist(candidate), ConfigCommitFailed.write);
      expect(store.user.read(['theme']), 'old');
      expect(blocked.existsSync(), isTrue);
      expect(configFile.readAsStringSync(), '{"theme":"old"}');
    });

    test('a cleanup failure preserves the original write rejection', () {
      final temporary = _File();
      when(() => temporary.parent).thenReturn(_Directory());
      when(temporary.existsSync).thenReturn(true);
      when(
        () => temporary.renameSync('settings'),
      ).thenThrow(const FileSystemException('write failed'));
      when(temporary.deleteSync).thenThrow(const FileSystemException('busy'));
      final store = ConfigDataSource(configFile: 'settings');
      final result = IOOverrides.runZoned(
        () => store.persist(ConfigLayer({'name': 'new'})),
        createFile: (_) => temporary,
      );
      expect(result, ConfigCommitFailed.write);
      expect(store.user.isEmpty, isTrue);
      verify(temporary.deleteSync).called(1);
    });

    test('renames corrupt JSON aside and starts fresh', () {
      configFile.writeAsStringSync('{ nope');
      final store = ConfigDataSource(configFile: configFile.path);

      final result = store.load();

      expect(result, isA<ConfigRecovered>());
      final backupPath = (result as ConfigRecovered).backupPath;
      expect(File(backupPath).readAsStringSync(), '{ nope');
      expect(configFile.existsSync(), isFalse);
      expect(store.user.isEmpty, isTrue);
    });

    test('does not overwrite an existing corrupt backup', () {
      configFile.writeAsStringSync('[]');
      File('${configFile.path}.bak').writeAsStringSync('first');
      final store = ConfigDataSource(configFile: configFile.path);

      final result = store.load() as ConfigRecovered;

      expect(result.backupPath, '${configFile.path}.bak.1');
      expect(File('${configFile.path}.bak').readAsStringSync(), 'first');
      expect(File(result.backupPath).readAsStringSync(), '[]');
    });

    test('numbers each corrupt backup past the first', () {
      configFile.writeAsStringSync('[]');
      File('${configFile.path}.bak').writeAsStringSync('first');
      File('${configFile.path}.bak.1').writeAsStringSync('second');
      final store = ConfigDataSource(configFile: configFile.path);

      final result = store.load() as ConfigRecovered;

      expect(result.backupPath, '${configFile.path}.bak.2');
      expect(File(result.backupPath).readAsStringSync(), '[]');
    });

    test('empty path is an in-memory seam', () {
      final store = ConfigDataSource(configFile: '')
        ..load()
        ..persist(ConfigLayer()..write(['app', 'themeName'], 'cow'));

      expect(store.user.read(['app', 'themeName']), 'cow');
    });
  });
}
