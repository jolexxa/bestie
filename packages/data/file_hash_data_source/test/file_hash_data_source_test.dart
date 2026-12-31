import 'dart:async';
import 'dart:convert';

import 'package:cancellation/cancellation.dart';
import 'package:file/file.dart';
import 'package:file_hash_data_source/file_hash_data_source.dart';
import 'package:file_verification/file_verification.dart';
import 'package:mocktail/mocktail.dart';
import 'package:process_host/process_host.dart';
import 'package:test/test.dart';

class _Runner extends Mock implements ProcessRunner {}

class _Fs extends Mock implements FileSystem {}

class _File extends Mock implements File {}

class _Hasher extends Mock implements FileHasher {}

void main() {
  const binary = '/tools/coreutils';
  const path = '/models/-raw & new\nline/雪.gguf';
  const arguments = ['sha256sum', '--binary', '--zero', '--', path];
  const digest =
      '5faa4eec3611556812c2d74b437c8c49add3f910f10063d801441f7d75cd5e3b';
  const record = '$digest *$path\x00';
  late _Runner runner;
  late _File file;
  late _Hasher local;
  late FileHashDataSource hashing;
  late CancellationTokenSource cancellation;

  setUp(() {
    runner = _Runner();
    local = _Hasher();
    file = _File();
    cancellation = CancellationTokenSource();
    final fs = _Fs();
    when(() => fs.file(path)).thenReturn(file);
    when(() => file.absolute).thenReturn(file);
    when(() => file.path).thenReturn(path);
    when(file.lengthSync).thenReturn(4 * 1024 * 1024);
    when(
      () => local.sha256Of(file, cancellation: cancellation.token),
    ).thenAnswer((_) async => const FileHashed(digest));
    hashing = FileHashDataSource(
      coreutils: binary,
      runner: runner,
      fileSystem: fs,
      local: local,
    );
  });

  Future<ProcessCaptureResult> command() => runner.runCaptured(
    binary,
    arguments: arguments,
    stop: cancellation.token.cancelled,
  );

  Future<FileHashResult> hash() => hashing.sha256Of(
    path,
    cancellation: cancellation.token,
  );

  ProcessCaptureCompleted completed(String output, {int code = 0}) =>
      ProcessCaptureCompleted(
        exit: ProcessExited(code),
        stdout: utf8.encode(output),
        stderr: const [],
      );

  final expected = isA<FileHashed>().having((r) => r.digest, 'digest', digest);

  test('hashes a large file as a single literal binary operand', () async {
    when(command).thenAnswer((_) async => completed(record));
    expect(await hash(), expected);
    verify(command).called(1);
    verifyZeroInteractions(local);
  });

  test('short files avoid starting a child', () async {
    when(file.lengthSync).thenReturn(256136);
    expect(await hash(), expected);
    verifyZeroInteractions(runner);
  });

  test('can verify locally if the bundled utility cannot start', () async {
    when(command).thenAnswer(
      (_) async => const ProcessCaptureNotStarted(
        SpawnFailure(function: 'spawn', message: 'no such file'),
      ),
    );
    expect(await hash(), expected);
    verify(
      () => local.sha256Of(file, cancellation: cancellation.token),
    ).called(1);
  });

  test('never accepts partial, malformed or extra output', () async {
    for (final output in [
      '',
      '$digest *name',
      '$record$record',
      '${digest.substring(1)} *name\x00',
      '${'z' * 64} *name\x00',
      '$digest *\x00',
    ]) {
      when(command).thenAnswer((_) async => completed(output));
      expect(await hash(), isA<FileHashFailed>());
    }
    verifyZeroInteractions(local);
  });

  test('an unsuccessful exit cannot supply a digest', () async {
    when(command).thenAnswer((_) async => completed(record, code: 1));
    expect(await hash(), isA<FileHashFailed>());
  });

  test('a file disappearing before it can be read fails the check', () async {
    when(file.lengthSync).thenThrow(const FileSystemException('gone'));
    expect(await hash(), isA<FileHashFailed>());
    verifyZeroInteractions(runner);
  });

  test('a cancelled request does not start reading', () async {
    cancellation.cancel();
    expect(await hash(), isA<FileHashCancelled>());
    verifyZeroInteractions(runner);
    verifyZeroInteractions(file);
  });

  test('a stop signal takes priority over a late digest', () async {
    final child = Completer<ProcessCaptureResult>();
    when(command).thenAnswer((_) => child.future);
    final pending = hash();
    verify(command).called(1);
    cancellation.cancel();
    child.complete(completed(record));
    expect(await pending, isA<FileHashCancelled>());
    verifyZeroInteractions(local);
  });
}
