import 'dart:convert';

import 'package:dart_mappable/dart_mappable.dart';
import 'package:file/file.dart';
import 'package:file/memory.dart';
import 'package:json_file/json_file.dart';
import 'package:test/test.dart';

const _dir = '/home/me/.bestie';
const _path = '$_dir/entry.json';

void main() {
  late MemoryFileSystem fileSystem;

  setUp(() {
    fileSystem = MemoryFileSystem.test();
  });

  test('reports inaccessible files separately from corrupt contents', () async {
    final denied = MemoryFileSystem.test(
      opHandle: (_, _) => throw const FileSystemException('denied'),
    );
    for (final result in [
      readJsonFileSync(denied, _path, _decode),
      await readJsonFile(denied, _path, _decode),
    ]) {
      expect(
        result,
        isA<StoreUnreadable<Object?>>().having(
          (r) => r.reason,
          'path',
          contains(_path),
        ),
      );
    }
    for (final result in [
      writeJsonFileSync(denied, _path, {}),
      await writeJsonFile(denied, _path, {}),
    ]) {
      expect(
        result,
        isA<StoreWriteFailed>().having(
          (r) => r.reason,
          'path',
          contains(_path),
        ),
      );
    }
  });

  test('schema errors on otherwise valid JSON identify the file', () async {
    await writeJsonFile(fileSystem, _path, {});
    Object invalid(String _) => throw MapperException.unknownType(Object);
    for (final result in [
      readJsonFileSync(fileSystem, _path, invalid),
      await readJsonFile(fileSystem, _path, invalid),
    ]) {
      expect(
        result,
        isA<StoreCorrupt<Object>>().having(
          (r) => r.reason,
          'path',
          contains(_path),
        ),
      );
    }
  });

  group('reading', () {
    test('reports nothing before any write', () async {
      expect(
        await readJsonFile(fileSystem, _path, _decode),
        isA<StoreAbsent<Object?>>(),
      );
      expect(
        readJsonFileSync(fileSystem, _path, _decode),
        isA<StoreAbsent<Object?>>(),
      );
    });

    test('round-trips what a write stored', () async {
      await writeJsonFile(fileSystem, _path, {'entry': true});

      final read = await readJsonFile(fileSystem, _path, _decode);
      expect((read as StoreLoaded<Object?>).value, {'entry': true});
      expect(
        (readJsonFileSync(fileSystem, _path, _decode) as StoreLoaded<Object?>)
            .value,
        {'entry': true},
      );
    });

    test('reports not-valid JSON as corrupt', () async {
      await fileSystem.directory(_dir).create(recursive: true);
      await fileSystem.file(_path).writeAsString('not json');

      expect(
        await readJsonFile(fileSystem, _path, _decode),
        isA<StoreCorrupt<Object?>>(),
      );
      expect(
        readJsonFileSync(fileSystem, _path, _decode),
        isA<StoreCorrupt<Object?>>(),
      );
    });
  });

  group('writing', () {
    test('creates the directory when missing', () async {
      expect(fileSystem.directory(_dir).existsSync(), false);

      expect(
        await writeJsonFile(fileSystem, _path, {}),
        isA<StoreWritten>(),
      );
      expect(writeJsonFileSync(fileSystem, _path, {}), isA<StoreWritten>());

      expect(fileSystem.directory(_dir).existsSync(), true);
      expect(fileSystem.file(_path).existsSync(), true);
    });

    test('never leaves a temporary file behind', () async {
      await writeJsonFile(fileSystem, _path, {});
      writeJsonFileSync(fileSystem, _path, {});

      expect(
        fileSystem.directory(_dir).listSync().map((entry) => entry.path),
        everyElement(_path),
      );
    });
  });
}

Object? _decode(String json) => jsonDecode(json) as Map<String, Object?>;
