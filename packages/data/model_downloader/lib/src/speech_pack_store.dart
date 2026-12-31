import 'dart:convert';
import 'dart:isolate';
import 'dart:typed_data';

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
    required this.job,
    required this.paths,
    required this.members,
    required this.rangeDigest,
    required this.metadata,
  });

  final String root;
  final String id;
  final DownloadJob job;
  final Map<String, String> paths;
  final List<SpeechMember> members;
  final String rangeDigest;
  final Map<String, String> metadata;

  String get notices => metadata.values.skip(1).join('\n\n');
  String get directory => p.join(root, id);
  String get staging => job.directory;
  String path(String role) => p.join(directory, paths[role]);
  Iterable<DownloadFile> get weights => job.files.where((f) => f.slice == null);
  Iterable<DownloadFile> get ranges => job.files.where((f) => f.slice != null);
  int get extractedBytes => members.fold(0, (sum, file) => sum + file.bytes);
  int get installedBytes =>
      weights.fold(extractedBytes, (sum, file) => sum + file.bytes);

  Iterable<String> get destinations sync* {
    yield directory;
    yield staging;
    for (final file in job.files) {
      yield job.targetPathFor(file);
    }
    for (final base in [staging, directory]) {
      for (final file in weights) {
        yield p.join(base, file.relativePath);
      }
      for (final file in members) {
        yield p.join(base, 'tokenizer', file.name);
      }
      for (final file in metadata.keys) {
        yield p.join(base, 'notices', file);
      }
    }
  }
}

@model
final class SpeechMember {
  const SpeechMember({
    required this.name,
    required this.bytes,
    required this.digest,
    required this.range,
    required this.offset,
  });

  final String name;
  final int bytes;
  final String digest;
  final int range;
  final int offset;
}

/// Resolves only the release's pinned pack. The exact manifest digest
/// also authenticates every allowed extraction name and byte offset.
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
      '6e1b3ba4e0a0c9addf2f5406d2e4c8eab5e40284353c1ff12f57f1309375e58e';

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
    final paths = <String, String>{};
    final weights = <DownloadFile>[];
    final ranges = <DownloadFile>[];
    final members = <SpeechMember>[];
    late String rangeDigest;
    for (final artifact in (data['artifacts']! as List).cast<_Json>()) {
      final filename = artifact['filename']! as String;
      final role = artifact['role']! as String;
      final url =
          'https://huggingface.co/${artifact['repo']}/resolve/'
          '${artifact['revision']}/$filename';
      final digest = artifact['sha256']! as String;
      if (role != 'tokenizer') {
        paths[role] = filename;
        weights.add(
          DownloadFile(
            url: url,
            relativePath: filename,
            bytes: artifact['size']! as int,
            sha256: digest,
          ),
        );
        continue;
      }
      paths[role] = 'tokenizer';
      rangeDigest = digest;
      for (final range in (artifact['ranges']! as List).cast<_Json>()) {
        final start = range['start']! as int;
        ranges.add(
          DownloadFile(
            url: url,
            relativePath: 'tokenizer-${ranges.length}.tar',
            bytes: (range['end']! as int) - start + 1,
            sha256: range['sha256']! as String,
            slice: DownloadSlice(
              offset: start,
              sourceBytes: artifact['archiveSize']! as int,
            ),
          ),
        );
      }
      for (final member in (artifact['members']! as List).cast<_Json>()) {
        members.add(
          SpeechMember(
            name: member['name']! as String,
            bytes: member['size']! as int,
            digest: member['sha256']! as String,
            range: member['rangeIndex']! as int,
            offset: member['offset']! as int,
          ),
        );
      }
    }
    final id = 'nemo-${data['sdk']}-v${data['version']}';
    return SpeechPackDefinition(
      root: root,
      id: id,
      job: DownloadJob(
        directory: p.join(root, '.$id.staging'),
        files: List.unmodifiable([...weights, ...ranges]),
      ),
      paths: Map.unmodifiable(paths),
      members: List.unmodifiable(members),
      rangeDigest: rangeDigest,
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

  String? _verifiedStamp;

  // Remember successful verification in this process only. Check the entire
  // directory on each use, including file sizes and content-change times.
  String? _stamp(SpeechPackDefinition plan, String directory) {
    if (_fs.typeSync(directory, followLinks: false) !=
        FileSystemEntityType.directory) {
      return null;
    }
    final expected = <String>{
      p.join(directory, 'tokenizer'),
      p.join(directory, 'notices'),
      for (final key in plan.metadata.keys) p.join(directory, 'notices', key),
      for (final file in plan.weights) p.join(directory, file.relativePath),
      for (final member in plan.members)
        p.join(directory, 'tokenizer', member.name),
    };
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
    for (final file in plan.weights) {
      if (!await _matches(
        p.join(directory, file.relativePath),
        file.bytes,
        file.sha256!,
      )) {
        return false;
      }
    }
    for (final file in plan.members) {
      if (!await _matches(
        p.join(directory, 'tokenizer', file.name),
        file.bytes,
        file.digest,
      )) {
        return false;
      }
    }
    return true;
  }

  Future<bool> _matches(String path, int size, String digest) async {
    final file = _fs.file(path);
    return _fs.typeSync(path, followLinks: false) ==
            FileSystemEntityType.file &&
        file.lengthSync() == size &&
        (await sha256.bind(file.openRead()).single).toString() == digest;
  }

  Future<int> verifiedBytes(SpeechPackDefinition plan) {
    if (_fs is LocalFileSystem) return Isolate.run(() => _verifiedBytes(plan));
    return _verifiedBytes(plan);
  }

  Future<int> _verifiedBytes(SpeechPackDefinition plan) async {
    var total = 0;
    for (final file in plan.job.files) {
      if (await _matches(
        plan.job.targetPathFor(file),
        file.bytes,
        file.sha256!,
      )) {
        total += file.bytes;
      }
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
    final ranges = [
      for (final range in plan.ranges)
        stage.childFile(range.relativePath).readAsBytesSync(),
    ];
    final digest = await sha256
        .bind(Stream<List<int>>.fromIterable(ranges))
        .single;
    if (digest.toString() != plan.rangeDigest) {
      throw const FormatException('Tokenizer archive checksum mismatch.');
    }
    // The archive repeats dictionary names and includes earlier configurations.
    // Only the pinned regular member at each verified offset is eligible.
    final output = stage.childDirectory('tokenizer')..createSync();
    for (final member in plan.members) {
      final range = ranges[member.range];
      final header = member.offset - 512;
      final name = utf8.decode(
        range.skip(header).take(100).takeWhile((b) => b != 0).toList(),
      );
      final bytes = Uint8List.sublistView(
        range,
        member.offset,
        member.offset + member.bytes,
      );
      if (name != './${member.name}' ||
          range[header + 156] != 48 ||
          sha256.convert(bytes).toString() != member.digest) {
        throw FormatException('Invalid tokenizer member: ${member.name}');
      }
      output.childFile(member.name).writeAsBytesSync(bytes, flush: true);
    }
    final notices = stage.childDirectory('notices')..createSync();
    for (final entry in plan.metadata.entries) {
      notices.childFile(entry.key).writeAsStringSync(entry.value, flush: true);
    }
    if (!await _verify(plan, plan.staging)) {
      throw const FormatException('Speech pack verification failed.');
    }
    for (final range in plan.ranges) {
      stage.childFile(range.relativePath).deleteSync();
    }
    if (_stamp(plan, plan.staging) == null) {
      throw const FormatException('Unexpected files in speech pack.');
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
