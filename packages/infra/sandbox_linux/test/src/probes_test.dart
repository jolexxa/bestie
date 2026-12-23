import 'dart:async';
import 'dart:io' show Process, ProcessException, ProcessSignal;

import 'package:fake_async/fake_async.dart';
import 'package:file/file.dart';
import 'package:mocktail/mocktail.dart';
import 'package:process/process.dart';
import 'package:sandbox/sandbox.dart';
import 'package:sandbox_linux/sandbox_linux.dart';
import 'package:test/test.dart';

class _Processes extends Mock implements ProcessManager {}

class _Child extends Mock implements Process {}

class _Files extends Mock implements FileSystem {}

class _File extends Mock implements File {}

void main() {
  late _Processes processes;
  late _Child child;
  late _File lsm;
  late RealKernelProbe probe;
  const command = ['/helper', 'probe-linux', 'private', 'local'];

  setUp(() {
    final files = _Files();
    lsm = _File();
    processes = _Processes();
    child = _Child();
    when(() => files.file('/sys/kernel/security/lsm')).thenReturn(lsm);
    when(() => lsm.existsSync()).thenReturn(true);
    when(() => processes.start(command)).thenAnswer((_) async => child);
    when(() => child.stdout).thenAnswer((_) => const Stream.empty());
    when(() => child.stderr).thenAnswer((_) => const Stream.empty());
    probe = RealKernelProbe(
      fileSystem: files,
      spawnerBinaryPath: '/helper',
      processes: processes,
    );
  });

  test('an exact Landlock entry is cached', () async {
    when(() => lsm.readAsStringSync()).thenReturn('yama,landlock\n');
    expect(await probe.landlockAvailable(), isTrue);
    expect(await probe.landlockAvailable(), isTrue);
    verify(() => lsm.readAsStringSync()).called(1);
  });

  test('an unreadable list cannot establish Landlock support', () async {
    when(() => lsm.readAsStringSync()).thenThrow(const FileSystemException());
    expect(await probe.landlockAvailable(), isFalse);
  });

  Future<ProbeResult> run() =>
      probe.check(ProcfsMode.private, NetworkTier.local);

  test('only the known unsupported code permits fallback', () async {
    when(() => child.exitCode).thenAnswer((_) async => 0);
    expect(await run(), isA<Supported>());
    when(() => child.exitCode).thenAnswer((_) async => 77);
    expect(await run(), isA<Unsupported>());
    when(() => child.exitCode).thenAnswer((_) async => 108);
    expect(await run(), isA<ProbeFailed>());
  });

  test('missing helper is a hard failure', () async {
    when(
      () => processes.start(command),
    ).thenThrow(const ProcessException('/helper', []));
    expect(await run(), isA<ProbeFailed>());
  });

  test('a stalled probe is killed and refused', () {
    fakeAsync((time) {
      when(() => child.exitCode).thenAnswer((_) => Completer<int>().future);
      when(() => child.kill(ProcessSignal.sigkill)).thenReturn(true);
      ProbeResult? result;
      unawaited(
        run().then((value) {
          result = value;
        }),
      );
      time.elapse(const Duration(seconds: 16));
      verify(() => child.kill(ProcessSignal.sigkill)).called(1);
      expect(result, isA<ProbeFailed>());
    });
  });
}
