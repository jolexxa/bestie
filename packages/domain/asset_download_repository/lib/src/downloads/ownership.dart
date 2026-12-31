import 'dart:async';
import 'dart:collection';

import 'package:asset_download_repository/src/asset_download_repository.dart';
import 'package:file/file.dart';
import 'package:intentions/intentions.dart';
import 'package:model_downloader/model_downloader.dart';
import 'package:model_index_store/model_index_store.dart';

@PartOf(AssetDownloadRepository)
class DownloadOwnership {
  DownloadOwnership(this._store, this._fs);
  final DownloadLedgerStore _store;
  final FileSystem _fs;

  static const leftovers = ['', '.part', '.part.meta', '.part.meta.tmp'];

  String _canonicalRoot(String root) {
    final paths = _fs.path;
    final base = _fs.directory(paths.normalize(root)).absolute;
    var ancestor = base;
    while (!ancestor.existsSync() && ancestor.parent.path != ancestor.path) {
      ancestor = ancestor.parent;
    }
    return paths.join(
      ancestor.resolveSymbolicLinksSync(),
      paths.relative(base.path, from: ancestor.path),
    );
  }

  String _target(String canonicalRoot, String relative) {
    final paths = _fs.path;
    final path = paths.normalize(paths.join(canonicalRoot, relative));
    return 'target:${path.toLowerCase()}';
  }

  Future<AssetLockResult> shareDirectory(SpeechPackDefinition plan) =>
      _store.share(_target(_canonicalRoot(plan.root), plan.id));

  /// A versioned directory is installed as a unit. Its children still need
  /// path checks, but opening four lock files per child can exhaust the
  /// process's file descriptor limit.
  Future<AssetLockResult> claim(
    DownloadJob job, {
    required Iterable<String> destinations,
    required String root,
    required String id,
    Iterable<String> contents = const [],
    Iterable<DownloadRecord> models = const [],
  }) async {
    final paths = _fs.path;
    final keys = <String>{'job:$id'};
    for (final model in models) {
      keys.add('job:${model.id}');
      for (final file in model.files) {
        keys.add(
          _source(
            Uri.https(
              'huggingface.co',
              '/${model.repo}/resolve/${model.revision ?? 'main'}/${file.path}',
            ),
          ),
        );
      }
    }
    for (final source in job.files) {
      keys.add(_source(Uri.parse(source.url)));
      if (source.sha256 case final digest?) {
        keys.add('digest:${digest.toLowerCase()}');
      }
    }
    try {
      final canonical = _canonicalRoot(root);
      final targets = destinations.toSet();
      for (final destination in {...targets, ...contents}) {
        if (!paths.isWithin(root, destination)) {
          return const AssetLockFailed('Unsafe download destination.');
        }
        final relative = paths.relative(destination, from: root);
        var part = paths.normalize(root);
        for (final segment in paths.split(relative)) {
          part = paths.join(part, segment);
          if (_fs.typeSync(part, followLinks: false) ==
              FileSystemEntityType.link) {
            return AssetLockFailed('Download path is a link: $part');
          }
        }
        final target = _target(canonical, relative);
        for (final suffix in leftovers) {
          if (_fs.typeSync('$destination$suffix', followLinks: false) ==
              FileSystemEntityType.link) {
            return AssetLockFailed(
              'Download path is a link: $destination$suffix',
            );
          }
          if (targets.contains(destination)) keys.add('$target$suffix');
        }
      }
      return await _store.claim(keys);
    } on FileSystemException catch (error) {
      return AssetLockFailed('Cannot verify download destinations: $error');
    }
  }

  String _source(Uri uri) {
    final host = switch (uri.host.toLowerCase()) {
      'hf.co' || 'www.huggingface.co' => 'huggingface.co',
      final name => name,
    };
    final segments = uri
        .normalizePath()
        .pathSegments
        .where((s) => s.isNotEmpty)
        .toList();
    if (host == 'huggingface.co' &&
        segments.length >= 5 &&
        segments[2] == 'raw') {
      segments[2] = 'resolve';
    }
    return 'source:$host/${segments.join('/').toLowerCase()}';
  }

  /// Transfer progress includes full shards. A size match is not proof of
  /// integrity. The worker checks each digest before reusing a complete file.
  int savedBytes(DownloadJob job, {bool includeShards = true}) {
    var sum = 0;
    for (final file in job.files) {
      final target = _fs.path.join(job.directory, file.relativePath);
      final completed = _fs.statSync(target);
      if (completed.type == FileSystemEntityType.file &&
          completed.size == file.bytes) {
        if (includeShards) sum += file.bytes;
        continue;
      }
      sum += ModelDownloader.partialBytes(_fs, target, file);
    }
    return sum;
  }
}

/// Only a live request can obtain a slot. A ledger row cannot schedule work.
@model
class DownloadSlots {
  final _waiting = Queue<DownloadSlot>();
  final _active = <DownloadSlot>{};
  static const capacity = 2;

  DownloadSlot request() {
    final slot = DownloadSlot._();
    _waiting.add(slot);
    _fill();
    return slot;
  }

  void finish(DownloadSlot slot) {
    if (_waiting.remove(slot)) slot._started.complete(false);
    _active.remove(slot);
    _fill();
  }

  void _fill() {
    while (_active.length < capacity && _waiting.isNotEmpty) {
      final slot = _waiting.removeFirst();
      _active.add(slot);
      slot._started.complete(true);
    }
  }
}

@model
final class DownloadSlot {
  DownloadSlot._();
  final _started = Completer<bool>();
  bool get waiting => !_started.isCompleted;
  Future<bool> get started => _started.future;
}

/// Serializes local commands without waiting for the transfer itself.
@model
class DownloadActions {
  Future<void> _tail = Future.value();
  Future<void> get settled => _tail;

  Future<T> run<T>(Future<T> Function() action) {
    final result = _tail.then((_) => action());
    _tail = result.then<void>((_) {}, onError: (Object _) {});
    return result;
  }
}
