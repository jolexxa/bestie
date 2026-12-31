import 'package:file/file.dart';
import 'package:mocktail/mocktail.dart';
import 'package:sandbox_grant_store/sandbox_grant_store.dart';
import 'package:test/test.dart';

class _File extends Mock implements File {}

class _Directory extends Mock implements Directory {}

class _Handle extends Mock implements RandomAccessFile {}

void main() {
  late _File file;
  late _Handle handle;
  late SandboxLocks locks;
  setUp(() {
    file = _File();
    handle = _Handle();
    when(() => file.parent).thenReturn(_Directory());
    when(() => file.openSync(mode: FileMode.append)).thenReturn(handle);
    locks = SandboxLocks(file);
  });

  test('transaction owns byte zero until release', () async {
    when(
      () => handle.lock(FileLock.blockingExclusive, 0, 1),
    ).thenAnswer((_) async => handle);
    final lease = await locks.transaction();
    verifyNever(handle.closeSync);
    lease.release();
    verify(handle.closeSync).called(1);
  });

  test('failed transaction closes its handle', () async {
    when(
      () => handle.lock(FileLock.blockingExclusive, 0, 1),
    ).thenThrow(const FileSystemException());
    await expectLater(locks.transaction(), throwsA(isA<FileSystemException>()));
    verify(handle.closeSync).called(1);
  });

  test('session owns a distinct byte', () {
    expect(() => locks.trySession(0), throwsArgumentError);
    final lease = locks.trySession(37)!;
    verify(() => handle.lockSync(FileLock.exclusive, 37, 38)).called(1);
    lease.release();
    verify(handle.closeSync).called(1);
  });

  test('only a lock conflict is a live peer', () {
    for (final code in [33, 5]) {
      when(
        () => handle.lockSync(FileLock.exclusive, 1, 2),
      ).thenThrow(FileSystemException('failure', '', OSError('error', code)));
      if (code == 33) {
        expect(locks.trySession(1), isNull);
      } else {
        expect(() => locks.trySession(1), throwsA(isA<FileSystemException>()));
      }
      verify(handle.closeSync).called(1);
    }
  });
}
