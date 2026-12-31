import 'dart:convert';
import 'dart:isolate';

import 'package:crypto/crypto.dart';
import 'package:file/file.dart';
import 'package:file/local.dart';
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
  }) : _fs = fileSystem;

  final String? assets;
  final String root;
  final FileSystem _fs;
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

  String? _verifiedStamp;

  // Remember successful verification in this process only. Check the entire
  // directory on each use, including file sizes and content-change times.
  String? _stamp(SpeechPackDefinition plan, String directory) {
    if (_fs.typeSync(directory, followLinks: false) !=
        FileSystemEntityType.directory) {
      return null;
    }
    final expected = plan._contents(directory);
    final files = _fs
        .directory(directory)
        .listSync(recursive: true, followLinks: false);
    final stamps = <String>[];
    for (final file in files) {
      if (!expected.remove(file.path) || file is Link) return null;
      final stat = file.statSync();
      stamps.add(
        '${file.path}/${stat.size}/${stat.changed.microsecondsSinceEpoch}/'
        '${stat.modified.microsecondsSinceEpoch}',
      );
    }
    if (expected.isNotEmpty) return null;
    stamps.sort();
    return stamps.join('\n');
  }

  Future<bool> ready(SpeechPackDefinition plan) async {
    final stamp = _stamp(plan, plan.directory);
    if (stamp == null) return false;
    if (stamp == _verifiedStamp && _fs is LocalFileSystem) return true;
    final verified = _fs is LocalFileSystem
        ? await Isolate.run(() => _verify(plan, plan.directory))
        : await _verify(plan, plan.directory);
    if (!verified || stamp != _stamp(plan, plan.directory)) return false;
    _verifiedStamp = stamp;
    return true;
  }

  Future<bool> _verify(SpeechPackDefinition plan, String directory) async {
    for (final entry in plan.metadata.entries) {
      final file = _fs.file(p.join(directory, 'notices', entry.key));
      if (!file.existsSync() || file.readAsStringSync() != entry.value) {
        return false;
      }
    }
    for (final file in plan.job.files) {
      if (!await _matches(directory, file)) return false;
    }
    return true;
  }

  Future<bool> _matches(String directory, DownloadFile expected) async {
    final file = _fs.file(p.join(directory, expected.relativePath));
    return _fs.typeSync(file.path, followLinks: false) ==
            FileSystemEntityType.file &&
        file.lengthSync() == expected.bytes &&
        (await sha256.bind(file.openRead()).single).toString() ==
            expected.sha256;
  }

  Future<int> verifiedBytes(SpeechPackDefinition plan) {
    if (_fs is LocalFileSystem) return Isolate.run(() => _verifiedBytes(plan));
    return _verifiedBytes(plan);
  }

  Future<int> _verifiedBytes(SpeechPackDefinition plan) async {
    var total = 0;
    for (final file in plan.job.files) {
      if (await _matches(plan.staging, file)) total += file.bytes;
    }
    return total;
  }

  Future<void> publish(SpeechPackDefinition plan) async {
    if (_fs is LocalFileSystem) {
      await Isolate.run(() => _publish(plan));
    } else {
      await _publish(plan);
    }
    _verifiedStamp = _stamp(plan, plan.directory);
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
    final stamp = _stamp(plan, plan.staging);
    if (stamp == null ||
        !await _verify(plan, plan.staging) ||
        stamp != _stamp(plan, plan.staging)) {
      throw const FormatException('Speech pack verification failed.');
    }
    // A different version has a different directory. Only an invalid
    // installation of this exact version may need to be replaced.
    final current = _fs.directory(plan.directory);
    if (current.existsSync()) {
      if (await ready(plan)) return;
      current.deleteSync(recursive: true);
    }
    stage.renameSync(plan.directory);
  }

  Future<void> remove(
    SpeechPackDefinition plan, {
    required bool installed,
  }) async {
    _verifiedStamp = null;
    for (final path in [plan.staging, if (installed) plan.directory]) {
      final folder = _fs.directory(path);
      if (folder.existsSync()) await folder.delete(recursive: true);
    }
  }
}
