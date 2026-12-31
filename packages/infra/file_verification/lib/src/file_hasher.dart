import 'package:cancellation/cancellation.dart';
import 'package:crypto/crypto.dart';
import 'package:file/file.dart';

/// Streams a file through sha256.
class FileHasher {
  const FileHasher();

  /// The lowercase hex digest of [file]'s contents. Reading stops at the
  /// next chunk once [cancellation] is requested.
  Future<FileHashResult> sha256Of(
    File file, {
    required CancellationToken cancellation,
  }) async {
    final digest = await sha256
        .bind(
          file.openRead().takeWhile(
            (_) => !cancellation.isCancellationRequested,
          ),
        )
        .single;
    return cancellation.isCancellationRequested
        ? const FileHashCancelled()
        : FileHashed('$digest');
  }
}

sealed class FileHashResult {
  const FileHashResult();
}

final class FileHashed extends FileHashResult {
  const FileHashed(this.digest);

  /// The lowercase hex digest.
  final String digest;
}

/// No digest was available for this file.
final class FileHashFailed extends FileHashResult {
  const FileHashFailed();
}

/// Hashing stopped part way because the download was cancelled.
final class FileHashCancelled extends FileHashResult {
  const FileHashCancelled();
}
