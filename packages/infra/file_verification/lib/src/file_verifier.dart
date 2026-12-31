import 'dart:convert';

import 'package:cancellation/cancellation.dart';
import 'package:crypto/crypto.dart';
import 'package:file/file.dart';
import 'package:file_verification/src/file_hasher.dart';
import 'package:json_file/json_file.dart';

/// Each file has an independent receipt. Concurrent writers can lose a cache
/// hit, but cannot replace the verification record of an unrelated file.
final class FileVerifier {
  const FileVerifier(this.directory, {this.hasher = const FileHasher()});

  final String directory;
  final FileHasher hasher;

  Future<FileVerification> verify(
    File file, {
    required int bytes,
    required String sha256,
    CancellationToken cancellation = CancellationToken.none,
    void Function()? onHash,
  }) async {
    final revision = _Revision.read(file, bytes);
    if (revision == null) return const FileUnavailable();
    final expected = sha256.toLowerCase();
    final receipt = _receipt(file);
    final match = FileVerified._(revision, expected);
    if (receipt != null && _matches(receipt, match)) return match;

    onHash?.call();
    final result = await _check(match, cancellation);
    if (result is FileVerified && receipt != null) _save(receipt, result);
    return result;
  }

  /// A new file stays private until the full checksum passes. Renaming can
  /// update ctime, so the receipt belongs to the final path and revision.
  Future<FileVerification> verifyAndPublish(
    File temporary, {
    required String destination,
    required int bytes,
    required String sha256,
    required CancellationToken cancellation,
  }) async {
    final revision = _Revision.read(temporary, bytes);
    if (revision == null) return const FileUnavailable();
    final checked = await _check(
      FileVerified._(revision, sha256.toLowerCase()),
      cancellation,
    );
    if (checked is! FileVerified) return checked;
    if (!checked.isCurrent) return const FileUnavailable();
    final file = temporary.renameSync(destination);
    final current = _Revision.read(file, bytes);
    if (current == null || current.modified != revision.modified) {
      return const FileUnavailable();
    }
    final published = FileVerified._(current, checked._digest);
    final receipt = _receipt(file);
    if (receipt != null) _save(receipt, published);
    return published;
  }

  Future<FileVerification> _check(
    FileVerified expected,
    CancellationToken cancellation,
  ) async {
    switch (await hasher.sha256Of(
      expected._revision.file,
      cancellation: cancellation,
    )) {
      case FileHashFailed():
        return const FileUnavailable();
      case FileHashCancelled():
        return const VerificationCancelled();
      case FileHashed(:final digest):
        if (!expected.isCurrent) return const FileUnavailable();
        if (digest != expected._digest) return ChecksumMismatch(digest);
        return expected;
    }
  }

  /// Moving the containing directory leaves each file's revision intact.
  void relocated(FileVerified verified, File destination) {
    final original = verified._revision;
    if (original.matches(destination)) {
      final receipt = _receipt(destination);
      if (receipt != null) _save(receipt, verified);
    }
    forget(original.file);
  }

  void forget(File file) {
    try {
      final receipt = _receipt(file);
      if (receipt != null && receipt.existsSync()) receipt.deleteSync();
    } on FileSystemException {
      // A read-only cache still requires a matching revision on each use.
    }
  }

  File? _receipt(File file) {
    final fs = file.fileSystem;
    final path = fs.path.normalize(file.absolute.path);
    final name = sha256.convert(utf8.encode(path));
    final receipt = fs.file(fs.path.join(directory, '$name.json'));
    for (final item in [directory, receipt.path]) {
      if (fs.typeSync(item, followLinks: false) == FileSystemEntityType.link) {
        return null;
      }
    }
    return receipt;
  }

  bool _matches(File receipt, FileVerified verified) {
    final stat = receipt.statSync();
    if (stat.type != FileSystemEntityType.file || stat.size > 1024) {
      return false;
    }
    final read = readJsonFileSync<Object?>(
      receipt.fileSystem,
      receipt.path,
      jsonDecode,
    );
    return read is StoreLoaded<Object?> && read.value == verified._stamp;
  }

  void _save(File receipt, FileVerified verified) {
    writeJsonFileSync(receipt.fileSystem, receipt.path, verified._stamp);
  }
}

sealed class FileVerification {
  const FileVerification();
}

final class FileVerified extends FileVerification {
  const FileVerified._(this._revision, this._digest);

  final _Revision _revision;
  final String _digest;

  String get _stamp =>
      'v1/$_digest/${_revision.size}/${_revision.modified}/${_revision.changed}';

  bool get isCurrent => _revision.matches(_revision.file);
}

/// Missing, wrong size or type, or changed during the check.
final class FileUnavailable extends FileVerification {
  const FileUnavailable();
}

final class VerificationCancelled extends FileVerification {
  const VerificationCancelled();
}

final class ChecksumMismatch extends FileVerification {
  const ChecksumMismatch(this.actual);

  final String actual;
}

final class _Revision {
  const _Revision(this.file, this.size, this.modified, this.changed);

  final File file;
  final int size;
  final int modified;
  final int changed;

  static _Revision? read(File file, int bytes) {
    final fs = file.fileSystem;
    if (fs.typeSync(file.path, followLinks: false) !=
        FileSystemEntityType.file) {
      return null;
    }
    final stat = file.statSync();
    if (stat.type != FileSystemEntityType.file || stat.size != bytes) {
      return null;
    }
    return _Revision(
      file,
      stat.size,
      stat.modified.microsecondsSinceEpoch,
      stat.changed.microsecondsSinceEpoch,
    );
  }

  bool matches(File target) {
    final other = read(target, size);
    return other != null &&
        other.modified == modified &&
        other.changed == changed;
  }
}
