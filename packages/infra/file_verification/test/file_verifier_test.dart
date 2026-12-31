import 'package:cancellation/cancellation.dart';
import 'package:crypto/crypto.dart';
import 'package:file/file.dart';
import 'package:file/memory.dart';
import 'package:file_verification/file_verification.dart';
import 'package:mocktail/mocktail.dart';
import 'package:test/test.dart';

class _Hasher extends Mock implements FileHasher {}

void main() {
  const cache = '/.checksums';
  const data = [1, 2, 3];
  final digest = sha256.convert(data).toString();
  late MemoryFileSystem fs;
  late File file;
  late List<String> opened;

  setUp(() {
    opened = [];
    fs = MemoryFileSystem.test(
      opHandle: (path, op) {
        if (op == FileSystemOp.open) opened.add(path);
      },
    );
    file = fs.file('/model')..writeAsBytesSync(data);
  });

  File receipt() => fs.directory(cache).listSync().single as File;

  Future<FileVerification> inspect(File source) =>
      const FileVerifier(cache).verify(
        source,
        bytes: data.length,
        sha256: digest,
      );

  Future<FileVerification> publish(File source) =>
      const FileVerifier(cache).verifyAndPublish(
        source,
        destination: '/final',
        bytes: data.length,
        sha256: digest,
        cancellation: CancellationToken.none,
      );

  test(
    'fresh readers share only a matching file and expected digest',
    () async {
      expect(await inspect(file), isA<FileVerified>());
      expect(await inspect(file), isA<FileVerified>());
      expect(opened, ['/model']);

      final other = fs.file('/other')..writeAsBytesSync(data);
      expect(await inspect(other), isA<FileVerified>());
      expect(
        await const FileVerifier(cache).verify(
          file,
          bytes: data.length,
          sha256: 'different',
        ),
        isA<ChecksumMismatch>(),
      );
      expect(await inspect(file), isA<FileVerified>());
      expect(opened, ['/model', '/other', '/model']);
    },
  );

  test('reports work only on a cache miss', () async {
    var hashes = 0;
    Future<FileVerification> check() => const FileVerifier(cache).verify(
      file,
      bytes: data.length,
      sha256: digest,
      onHash: () => hashes++,
    );

    expect(await check(), isA<FileVerified>());
    expect(hashes, 1);
    expect(await check(), isA<FileVerified>());
    expect(hashes, 1);
  });

  test('a read-only receipt cannot validate a replacement', () async {
    fs = MemoryFileSystem.test(
      opHandle: (path, op) {
        if (op == FileSystemOp.delete) {
          throw const FileSystemException('read-only');
        }
      },
    );
    final source = fs.file('/source')..writeAsBytesSync(data);
    expect(await inspect(source), isA<FileVerified>());
    const FileVerifier(cache).forget(source);
    expect(receipt().existsSync(), isTrue);
    source.writeAsBytesSync([0, 0, 0]);
    expect(await inspect(source), isA<ChecksumMismatch>());
  });

  test('a same-size edit must pass a new checksum', () async {
    final verified = await inspect(file) as FileVerified;
    file.writeAsBytesSync([3, 2, 1]);
    expect(verified.isCurrent, isFalse);
    expect(await inspect(file), isA<ChecksumMismatch>());
    expect(await inspect(file), isA<ChecksumMismatch>());
    file.writeAsBytesSync(data);
    expect(await inspect(file), isA<FileVerified>());
    expect(await inspect(file), isA<FileVerified>());
    expect(opened, hasLength(4));
  });

  test(
    'missing files, wrong lengths and links never get a cache hit',
    () async {
      expect(await inspect(file), isA<FileVerified>());
      file.writeAsBytesSync([0]);
      expect(await inspect(file), isA<FileUnavailable>());
      file.deleteSync();
      expect(await inspect(file), isA<FileUnavailable>());
      fs.file('/other').writeAsBytesSync(data);
      fs.link(file.path).createSync('/other');
      expect(await inspect(file), isA<FileUnavailable>());
      expect(opened, hasLength(1));
    },
  );

  test(
    'a failed hash neither publishes the file nor earns a receipt',
    () async {
      final hasher = _Hasher();
      when(
        () => hasher.sha256Of(file, cancellation: CancellationToken.none),
      ).thenAnswer((_) async => const FileHashFailed());
      final result = await FileVerifier(cache, hasher: hasher).verifyAndPublish(
        file,
        destination: '/final',
        bytes: data.length,
        sha256: digest,
        cancellation: CancellationToken.none,
      );
      expect(result, isA<FileUnavailable>());
      expect(file.existsSync(), isTrue);
      expect(fs.file('/final').existsSync(), isFalse);
      expect(fs.directory(cache).existsSync(), isFalse);
    },
  );

  test('a concurrent edit cannot earn a receipt', () async {
    final hasher = _Hasher();
    when(
      () => hasher.sha256Of(file, cancellation: CancellationToken.none),
    ).thenAnswer((_) async {
      file.writeAsBytesSync([2, 2, 2]);
      return FileHashed(digest);
    });
    final result = await FileVerifier(cache, hasher: hasher).verify(
      file,
      bytes: data.length,
      sha256: digest,
    );
    expect(result, isA<FileUnavailable>());
    expect(await inspect(file), isA<ChecksumMismatch>());
    expect(fs.directory(cache).existsSync(), isFalse);
  });

  test('missing, corrupt or oversized receipts are rebuilt once', () async {
    expect(await inspect(file), isA<FileVerified>());
    for (final invalid in ['[', '{}', 'X' * 1025]) {
      receipt().writeAsStringSync(invalid);
      expect(await inspect(file), isA<FileVerified>());
      expect(await inspect(file), isA<FileVerified>());
    }
    const FileVerifier(cache).forget(file);
    expect(fs.directory(cache).listSync(), isEmpty);
    expect(await inspect(file), isA<FileVerified>());
    expect(opened, hasLength(5));
  });

  test('a cache symlink is never trusted or written through', () async {
    expect(await inspect(file), isA<FileVerified>());
    final previous = receipt();
    final target = previous.renameSync('/original');
    fs.link(previous.path).createSync(target.path);
    expect(await inspect(file), isA<FileVerified>());
    const FileVerifier(cache).forget(file);
    expect(fs.link(previous.path).existsSync(), isTrue);
    expect(target.existsSync(), isTrue);
    expect(opened, hasLength(2));
  });

  test('a read-only cache still checks the file', () async {
    fs.file(cache).writeAsStringSync('preserve');
    expect(await inspect(file), isA<FileVerified>());
    expect(await inspect(file), isA<FileVerified>());
    expect(fs.file(cache).readAsStringSync(), 'preserve');
    expect(opened, hasLength(2));
  });

  test(
    'a partial file earns a receipt only at its verified final path',
    () async {
      final published = await publish(file) as FileVerified;
      expect(published.isCurrent, isTrue);
      expect(file.existsSync(), isFalse);
      expect(await inspect(fs.file('/final')), isA<FileVerified>());
      expect(opened, ['/model']);
      expect(fs.directory(cache).listSync(), hasLength(1));
    },
  );

  test('a rejected partial is never published', () async {
    file.writeAsBytesSync([0]);
    expect(await publish(file), isA<FileUnavailable>());
    file.writeAsBytesSync([1, 2, 0]);
    expect(await publish(file), isA<ChecksumMismatch>());
    expect(fs.file('/final').existsSync(), isFalse);
    expect(fs.directory(cache).existsSync(), isFalse);
  });

  test(
    'cancellation records no checksum and leaves the partial in place',
    () async {
      final source = CancellationTokenSource()..cancel();
      final result = await const FileVerifier(cache).verifyAndPublish(
        file,
        destination: '/final',
        bytes: data.length,
        sha256: digest,
        cancellation: source.token,
      );
      expect(result, isA<VerificationCancelled>());
      expect(file.existsSync(), isTrue);
      expect(fs.file('/final').existsSync(), isFalse);
      expect(fs.directory(cache).existsSync(), isFalse);
    },
  );

  test('directory publication preserves only unchanged revisions', () async {
    final stage = fs.directory('/stage')..createSync();
    final original = stage.childFile('weights')..writeAsBytesSync(data);
    final first = await inspect(original) as FileVerified;
    final published = stage.renameSync('/published').childFile('weights');
    const FileVerifier(cache).relocated(first, published);
    expect(fs.directory(cache).listSync(), hasLength(1));
    final second = await inspect(published) as FileVerified;
    expect(opened, ['/stage/weights']);

    final replaced = published.renameSync('/replaced')
      ..writeAsBytesSync([0, 0, 0]);
    const FileVerifier(cache).relocated(second, replaced);
    expect(await inspect(replaced), isA<ChecksumMismatch>());
    expect(fs.directory(cache).listSync(), isEmpty);
  });
}
