/// Computes file digests without following the user's shell path.
library;

import 'package:cancellation/cancellation.dart';
import 'package:file/file.dart';
import 'package:file_verification/file_verification.dart';
import 'package:intentions/intentions.dart';
import 'package:process_host/process_host.dart';

@dataSource
class FileHashDataSource {
  const FileHashDataSource({
    required this.coreutils,
    required this.runner,
    required this.fileSystem,
    this.local = const FileHasher(),
  });

  final String coreutils;
  final ProcessRunner runner;
  final FileSystem fileSystem;
  final FileHasher local;

  // Below this size process startup costs more than hashing a voice file.
  static const int _nativeThreshold = 4 * 1024 * 1024;
  static final _binaryRecord = RegExp(r'^([0-9a-f]{64}) \*[^\x00]+\x00$');

  Future<FileHashResult> sha256Of(
    String path, {
    required CancellationToken cancellation,
  }) async {
    if (cancellation.isCancellationRequested) return const FileHashCancelled();
    final file = fileSystem.file(path);
    try {
      if (file.lengthSync() < _nativeThreshold) {
        return await local.sha256Of(file, cancellation: cancellation);
      }
      final result = await runner.runCaptured(
        coreutils,
        arguments: [
          'sha256sum',
          '--binary',
          '--zero',
          '--',
          file.absolute.path,
        ],
        stop: cancellation.cancelled,
      );
      if (cancellation.isCancellationRequested) {
        return const FileHashCancelled();
      }
      switch (result) {
        case ProcessCaptureNotStarted():
          return await local.sha256Of(file, cancellation: cancellation);
        case ProcessCaptureCompleted(
          exit: ProcessExited(code: 0),
          :final stdout,
        ):
          final digest = _binaryRecord.firstMatch(String.fromCharCodes(stdout));
          if (digest != null) return FileHashed(digest[1]!);
        case ProcessCaptureCompleted():
          break;
      }
      return const FileHashFailed();
    } on FileSystemException {
      return const FileHashFailed();
    }
  }
}
