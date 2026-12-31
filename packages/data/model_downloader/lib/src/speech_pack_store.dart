import 'dart:convert';
import 'dart:isolate';

import 'package:crypto/crypto.dart';
import 'package:file/file.dart';
import 'package:file/local.dart';
import 'package:file_verification/file_verification.dart';
import 'package:intentions/intentions.dart';
import 'package:model_downloader/src/download_job.dart';
import 'package:path/path.dart' as p;

typedef _Json = Map<String, Object?>;

@model
final class SpeechPackDefinition {
  SpeechPackDefinition({
    required this.root,
    required this.id,
    required DownloadFile recognizer,
    required List<DownloadFile> checkpoint,
    required List<DownloadFile> voices,
    required this.metadata,
  }) : _recognizer = recognizer,
       job = DownloadJob(
         directory: p.join(root, '.$id.staging'),
         verificationRoot: root,
         access: const DownloadAccess('https://huggingface.co', null),
         files: List.unmodifiable([recognizer, ...checkpoint, ...voices]),
       );

  final String root;
  final String id;
  final DownloadJob job;
  final DownloadFile _recognizer;
  final Map<String, String> metadata;

  String get notices => metadata.values.skip(1).join('\n\n');
  String get directory => p.join(root, id);
  String get staging => job.directory;
  String get asr => p.join(directory, _recognizer.relativePath);
  String get tts => p.join(directory, 'tts');
  String get voices => p.join(directory, 'voices');

  Set<String> _contents(String base) => {
    p.join(base, 'tts'),
    p.join(base, 'voices'),
    p.join(base, 'notices'),
    for (final file in job.files) p.join(base, file.relativePath),
    for (final file in metadata.keys) p.join(base, 'notices', file),
  };

  List<String> get directories => [staging, directory];
  Iterable<String> get contents => directories.expand(_contents);
}

/// Resolves only the release's pinned pack. The manifest digest authenticates
/// every source, destination, byte count, model checksum and notice.
@dataSource
class SpeechPackStore {
  SpeechPackStore({
    required this.assets,
    required this.root,
    FileSystem fileSystem = const LocalFileSystem(),
    FileHasher hasher = const FileHasher(),
  }) : _fs = fileSystem,
       _hasher = hasher;

  final String? assets;
  final String root;
  final FileSystem _fs;
  final FileHasher _hasher;
  static const manifestDigest =
      '8c3891dd180ae9463555b7511cc521e7ccaff8662b066558ae82ef0ab433f75f';

  String _read(String name, String digest) {
    final text = _fs
        .file(p.join(assets!, name))
        .readAsStringSync()
        .replaceAll('\r\n', '\n');
    if (sha256.convert(utf8.encode(text)).toString() != digest) {
      throw FormatException('Damaged speech metadata: $name');
    }
    return text;
  }

  SpeechPackDefinition read() {
    if (assets == null) throw const FormatException('Speech assets missing');
    final raw = _read('manifest.json', manifestDigest);
    final data = jsonDecode(raw) as _Json;
    final metadata = {
      'manifest.json': raw,
      for (final entry in (data['notices']! as _Json).entries)
        entry.key: _read(entry.key, entry.value! as String),
    };
    late DownloadFile recognizer;
    final checkpoint = <DownloadFile>[];
    final voices = <DownloadFile>[];
    for (final artifact in (data['artifacts']! as List).cast<_Json>()) {
      final filename = artifact['filename']! as String;
      final role = artifact['role']! as String;
      final file = DownloadFile(
        url:
            'https://huggingface.co/${artifact['repo']}/resolve/'
            '${artifact['revision']}/$filename',
        relativePath: p.joinAll([
          if (role == 'tts') 'tts',
          ...p.posix.split(filename),
        ]),
        bytes: artifact['size']! as int,
        sha256: artifact['sha256']! as String,
      );
      switch (role) {
        case 'asr':
          recognizer = file;
        case 'tts':
          checkpoint.add(file);
        case 'voice':
          voices.add(file);
      }
    }
    return SpeechPackDefinition(
      root: root,
      id: 'speech-v${data['version']}',
      recognizer: recognizer,
      checkpoint: checkpoint,
      voices: voices,
      metadata: Map.unmodifiable(metadata),
    );
  }

  String get volumePath {
    var dir = _fs.directory(root);
    while (!dir.existsSync() && dir.path != dir.parent.path) {
      dir = dir.parent;
    }
    return dir.path;
  }

  bool staged(SpeechPackDefinition plan) =>
      _fs.directory(plan.staging).existsSync();
  bool installed(SpeechPackDefinition plan) =>
      _fs.directory(plan.directory).existsSync();

  /// Only an explicitly requested installation may stage a reusable model.
  /// Copying gives each version an independent lifetime. The copy must pass
  /// the same checksum as a downloaded file before it can be used.
  Future<void> stageRecognizer(SpeechPackDefinition plan) async {
    final model = plan._recognizer;
    final target = plan.job.targetPathFor(model);
    if (_fs.file(target).existsSync() ||
        _fs.file('$target.part').existsSync()) {
      return;
    }
    for (final base in [plan.directory, p.join(root, 'nemo-0.4.0-v1')]) {
      if (_fs.typeSync(base, followLinks: false) !=
          FileSystemEntityType.directory) {
        continue;
      }
      final path = p.join(base, model.relativePath);
      if (_fs.typeSync(path, followLinks: false) != FileSystemEntityType.file) {
        continue;
      }
      try {
        final source = _fs.file(path);
        if (source.lengthSync() != model.bytes) continue;
        await _fs.directory(plan.staging).create(recursive: true);
        await source.copy(target);
        return;
      } on FileSystemException {
        // A previous version can disappear during the upgrade.
        continue;
      }
    }
  }

  /// A fast preflight for setup. The contents still require verification.
  bool hasFiles(SpeechPackDefinition plan) => _complete(plan, plan.directory);

  bool _complete(SpeechPackDefinition plan, String directory) {
    if (_fs.typeSync(directory, followLinks: false) !=
        FileSystemEntityType.directory) {
      return false;
    }
    final expected = plan._contents(directory);
    final files = _fs
        .directory(directory)
        .listSync(recursive: true, followLinks: false);
    for (final file in files) {
      if (!expected.remove(file.path) || file is Link) return false;
    }
    if (expected.isNotEmpty) return false;
    for (final entry in plan.metadata.entries) {
      final file = _fs.file(p.join(directory, 'notices', entry.key));
      if (!file.existsSync() || file.readAsStringSync() != entry.value) {
        return false;
      }
    }
    for (final file in plan.job.files) {
      final stat = _fs.statSync(p.join(directory, file.relativePath));
      if (stat.type != FileSystemEntityType.file || stat.size != file.bytes) {
        return false;
      }
    }
    return true;
  }

  Future<bool> ready(SpeechPackDefinition plan) {
    if (_fs is LocalFileSystem) return Isolate.run(() => _ready(plan));
    return _ready(plan);
  }

  Future<bool> _ready(SpeechPackDefinition plan) async =>
      await _verify(plan, plan.directory) != null;

  Future<Map<String, FileVerified>?> _verify(
    SpeechPackDefinition plan,
    String directory,
  ) async {
    if (!_complete(plan, directory)) return null;
    final verifier = FileVerifier(plan.job.checksums, hasher: _hasher);
    final verified = <String, FileVerified>{};
    for (final file in plan.job.files) {
      final result = await _check(verifier, directory, file);
      if (result is! FileVerified) return null;
      verified[file.relativePath] = result;
    }
    return _unchanged(plan, directory, verified) ? verified : null;
  }

  bool _unchanged(
    SpeechPackDefinition plan,
    String directory,
    Map<String, FileVerified> verified,
  ) =>
      _complete(plan, directory) &&
      verified.values.every((file) => file.isCurrent);

  Future<FileVerification> _check(
    FileVerifier verifier,
    String directory,
    DownloadFile expected,
  ) {
    final digest = expected.sha256;
    if (digest == null) return Future.value(const FileUnavailable());
    return verifier.verify(
      _fs.file(p.join(directory, expected.relativePath)),
      bytes: expected.bytes,
      sha256: digest,
    );
  }

  Future<int> verifiedBytes(SpeechPackDefinition plan) {
    if (_fs is LocalFileSystem) return Isolate.run(() => _verifiedBytes(plan));
    return _verifiedBytes(plan);
  }

  Future<int> _verifiedBytes(SpeechPackDefinition plan) async {
    final verifier = FileVerifier(plan.job.checksums, hasher: _hasher);
    var total = 0;
    for (final file in plan.job.files) {
      final result = await _check(verifier, plan.staging, file);
      if (result is FileVerified) total += file.bytes;
    }
    return total;
  }

  Future<void> publish(SpeechPackDefinition plan) {
    if (_fs is LocalFileSystem) return Isolate.run(() => _publish(plan));
    return _publish(plan);
  }

  Future<void> _publish(SpeechPackDefinition plan) async {
    final stage = _fs.directory(plan.staging);
    final notices = stage.childDirectory('notices');
    final paths = [
      stage.path,
      notices.path,
      for (final name in plan.metadata.keys) notices.childFile(name).path,
    ];
    for (final path in paths) {
      if (_fs.typeSync(path, followLinks: false) == FileSystemEntityType.link) {
        throw const FormatException('Speech pack metadata path is a link.');
      }
    }
    notices.createSync();
    for (final entry in plan.metadata.entries) {
      notices.childFile(entry.key).writeAsStringSync(entry.value, flush: true);
    }
    final verified = await _verify(plan, plan.staging);
    if (verified == null) {
      throw const FormatException('Speech pack verification failed.');
    }
    // A different version has a different directory. Only an invalid
    // installation of this exact version may need to be replaced.
    final current = _fs.directory(plan.directory);
    if (current.existsSync()) {
      if (await _ready(plan)) return;
      if (!_unchanged(plan, plan.staging, verified)) {
        throw const FormatException('Speech pack changed before publication.');
      }
      current.deleteSync(recursive: true);
    }
    stage.renameSync(plan.directory);
    final verifier = FileVerifier(plan.job.checksums, hasher: _hasher);
    for (final entry in verified.entries) {
      verifier.relocated(entry.value, current.childFile(entry.key));
    }
  }

  Future<void> remove(
    SpeechPackDefinition plan, {
    required bool installed,
  }) async {
    final verifier = FileVerifier(plan.job.checksums, hasher: _hasher);
    for (final path in [plan.staging, if (installed) plan.directory]) {
      final folder = _fs.directory(path);
      if (folder.existsSync()) await folder.delete(recursive: true);
      for (final file in plan.job.files) {
        verifier.forget(folder.childFile(file.relativePath));
      }
    }
  }
}
