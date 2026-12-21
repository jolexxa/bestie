import 'package:file/file.dart';
import 'package:file/memory.dart';
import 'package:provider_models_store/provider_models_store.dart';
import 'package:provider_protocol/provider_protocol.dart';
import 'package:test/test.dart';

const _dir = '/home/me/.bestie/provider';
const _path = '$_dir/openrouter.json';

final _entry = ProviderModelsEntry(
  fetchedAt: DateTime.utc(2026, 11, 28),
  models: [
    const ProviderModelInfo(
      id: 'org/model',
      name: 'Model',
      contextLength: 8192,
      supportsTools: true,
    ),
  ],
);

void main() {
  late MemoryFileSystem fileSystem;
  late List<String> operations;

  setUp(() {
    operations = [];
    fileSystem = MemoryFileSystem.test(
      opHandle: (context, operation) => operations.add('$operation $context'),
    );
  });

  ProviderModelsStore store([FileSystem? system]) =>
      ProviderModelsStore(dir: _dir, fileSystem: system ?? fileSystem);

  group('ProviderModelsStore', () {
    test(
      'removes only the requested cache and tolerates repeat removal',
      () async {
        final cache = store();
        await fileSystem.directory(_dir).create(recursive: true);
        await cache.write('openrouter', _entry);
        await cache.write('fireworks', _entry);
        expect(await cache.remove('openrouter'), isA<StoreRemoved>());
        expect(await cache.remove('openrouter'), isA<StoreRemoved>());
        expect(await cache.read('openrouter'), isA<StoreAbsent<Object?>>());
        expect(await cache.read('fireworks'), isA<StoreLoaded<Object?>>());
      },
    );

    test('reports which cache could not be removed', () async {
      final blocked = MemoryFileSystem.test(
        opHandle: (_, _) => throw const FileSystemException('denied'),
      );
      expect(
        await store(blocked).remove('openrouter'),
        isA<StoreRemoveFailed>().having(
          (r) => r.reason,
          'message',
          contains(_path),
        ),
      );
    });

    test('reads nothing before the first write', () async {
      expect(await store().read('openrouter'), isA<StoreAbsent<Object?>>());
    });

    test('writes through a temporary file and reads the entry back', () async {
      await fileSystem.directory(_dir).create(recursive: true);

      expect(await store().write('openrouter', _entry), isA<StoreWritten>());

      expect(await store().read('openrouter'), isA<StoreLoaded<Object?>>());

      expect(
        fileSystem.directory(_dir).listSync(),
        unorderedEquals([
          isA<File>().having(
            (file) => file.path,
            'path',
            _path,
          ),
        ]),
      );
      expect(
        operations.last,
        isNot(contains('.tmp')),
        reason: 'the temporary file is renamed over the cache',
      );
    });

    test('names each provider its own file', () async {
      await fileSystem.directory(_dir).create(recursive: true);

      await store().write('openrouter', _entry);
      await store().write('fireworks', _entry);
      await store().write('custom', _entry);

      expect(
        fileSystem.directory(_dir).listSync().map((entry) => entry.path),
        unorderedEquals([
          '$_dir/openrouter.json',
          '$_dir/fireworks.json',
          '$_dir/custom.json',
        ]),
      );
    });

    test('round-trips the fetched time and model facts', () async {
      await store().write('openrouter', _entry);

      final read = await store().read('openrouter');
      expect(read, isA<StoreLoaded<ProviderModelsEntry>>());
      final loaded = (read as StoreLoaded<ProviderModelsEntry>).value;
      expect(loaded.fetchedAt, DateTime.utc(2026, 11, 28));
      expect(loaded.models.single.id, 'org/model');
      expect(loaded.models.single.supportsTools, true);
      expect(loaded.models.single.contextLength, 8192);
    });

    test('creates the cache directory when missing', () async {
      expect(fileSystem.directory(_dir).existsSync(), false);

      expect(await store().write('openrouter', _entry), isA<StoreWritten>());

      expect(fileSystem.directory(_dir).existsSync(), true);
    });

    test('reads a corrupt cache as corrupt', () async {
      await fileSystem.file(_path).parent.create(recursive: true);
      await fileSystem.file(_path).writeAsString('not json');

      expect(await store().read('openrouter'), isA<StoreCorrupt<Object?>>());
    });

    test('reads a schema mismatch as corrupt', () async {
      await fileSystem.file(_path).parent.create(recursive: true);
      await fileSystem
          .file(_path)
          .writeAsString('{"fetched_at": "yesterday", "models": "nope"}');

      expect(await store().read('openrouter'), isA<StoreCorrupt<Object?>>());
    });
  });

  group('ProviderModelsEntry', () {
    test('is fresh within the ttl', () {
      final now = DateTime.utc(2026, 11, 28, 12);

      expect(
        _entry.freshFor(const Duration(days: 1), now),
        true,
      );
      expect(
        _entry.freshFor(
          const Duration(days: 1),
          DateTime.utc(2026, 11, 28, 23, 59),
        ),
        true,
      );
    });

    test('is stale past the ttl', () {
      expect(
        _entry.freshFor(
          const Duration(days: 1),
          DateTime.utc(2026, 11, 29, 12),
        ),
        false,
      );
      expect(
        _entry.freshFor(
          const Duration(days: 1),
          DateTime.utc(2026, 11, 27),
        ),
        false,
      );
    });
  });
}
