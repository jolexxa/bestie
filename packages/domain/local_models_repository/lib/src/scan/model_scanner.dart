import 'dart:convert';
import 'dart:isolate';

import 'package:collection/collection.dart';
import 'package:file/file.dart';
import 'package:file/local.dart';
import 'package:gguf_io/gguf_io.dart';
import 'package:intentions/intentions.dart';
import 'package:local_models_repository/src/local_models_repository.dart';
import 'package:local_models_repository/src/models/local_model.dart';
import 'package:local_models_repository/src/models/model_source.dart';
import 'package:local_models_repository/src/models/quant_type.dart';
import 'package:local_models_repository/src/models/unsupported_reason.dart';
import 'package:local_models_repository/src/support/gguf_file_name.dart';
import 'package:local_models_repository/src/support/inferred_repo.dart';
import 'package:local_models_repository/src/support/local_id.dart';
import 'package:local_models_repository/src/support/model_family.dart';
import 'package:local_models_repository/src/support/model_task.dart';
import 'package:local_server_protocol/local_server_protocol.dart';

/// Finds every GGUF model under a set of folders and reads what each one is,
/// on a background isolate so header reads never stall the UI.
///
/// Each split model is listed once, by its first file, with every file's
/// size counted. Adapters and LoRAs are skipped, as are
/// hidden entries and `node_modules`. A file that is found under two folders
/// is listed under the first. A file whose size and modification time have
/// not changed since the last scan is not read again.
@PartOf(LocalModelsRepository)
class ModelScanner {
  ModelScanner({FileSystem fileSystem = const LocalFileSystem()})
    : _fileSystem = fileSystem,
      _reader = GgufReader(fileSystem: fileSystem);

  static const _skippedFolders = {'node_modules'};

  final FileSystem _fileSystem;
  final GgufReader _reader;
  Map<String, _Described> _described = const {};

  Future<List<LocalGguf>> scan(List<String> roots) async {
    final previous = _described;
    final scan = await Isolate.run(() => _scan(roots, previous));
    _described = scan.described;
    return scan.models;
  }

  _Scan _scan(List<String> roots, Map<String, _Described> previous) {
    final described = <String, _Described>{};
    for (final root in roots) {
      for (final path in _modelsUnder(root)) {
        if (described.containsKey(path)) continue;
        described[path] = _describe(
          root,
          GgufFileName(path, paths: _fileSystem.path),
          previous[path],
        );
      }
    }
    return _Scan(described);
  }

  /// Linked files are followed; linked folders are not, so a link cycle
  /// cannot trap the walk. A folder that cannot be listed is skipped.
  Iterable<String> _modelsUnder(String folder) sync* {
    final List<FileSystemEntity> entries;
    try {
      entries = _fileSystem.directory(folder).listSync(followLinks: false)
        ..sort((first, second) => first.path.compareTo(second.path));
    } on FileSystemException {
      return;
    }
    for (final entry in entries) {
      final name = _fileSystem.path.basename(entry.path);
      yield* switch (entry) {
        _ when name.startsWith('.') => const <String>[],
        Directory() when _skippedFolders.contains(name) => const <String>[],
        Directory() => _modelsUnder(entry.path),
        _ when _isFirstModelFile(entry.path) => [
          _fileSystem.path.normalize(entry.path),
        ],
        _ => const <String>[],
      };
    }
  }

  bool _isFirstModelFile(String path) {
    final name = GgufFileName(path, paths: _fileSystem.path);
    return (name.isModel && name.isFirstShard ||
            name.isProjector && name.shardCount == 1) &&
        _fileSystem.isFileSync(path);
  }

  /// What [name] is, from [previous] when the file is unchanged since.
  _Described _describe(String root, GgufFileName name, _Described? previous) {
    final source = ScannedSource(
      root: root,
      inferredRepo: inferRepo(root, name.path, _fileSystem.path),
    );
    final shards = <IndexedFile>[];
    final file = _ScannedFile(name: name, shards: shards, source: source);
    try {
      for (final path in name.shardPaths) {
        final stat = _fileSystem.file(path).statSync();
        if (stat.type != FileSystemEntityType.file) continue;
        shards.add(
          IndexedFile(
            path: path,
            size: stat.size,
            modifiedMicros: stat.modified.microsecondsSinceEpoch,
          ),
        );
      }
      if (shards.isEmpty || shards.first.path != name.path) {
        return const _Described.unstamped(null);
      }
      final stamp = List<IndexedFile>.unmodifiable(shards);
      return switch (previous) {
        final previous?
            when const ListEquality<IndexedFile>().equals(
              stamp,
              previous.stamp,
            ) =>
          previous.from(source),
        _ => _read(stamp, file),
      };
    } on FileSystemException catch (error) {
      return _Described.unstamped(file.unreadable(error.message));
    }
  }

  /// A file that could not be opened is read again next time, since it may
  /// open then.
  _Described _read(List<IndexedFile> stamp, _ScannedFile file) =>
      switch (_reader.read(file.name.path)) {
        GgufRead(:final header)
            when header.generalType == 'mmproj' ||
                header.architecture == 'clip' &&
                    (file.name.isProjector ||
                        header.visionProjectorType != null ||
                        header.audioProjectorType != null ||
                        header.hasVisionEncoder == true ||
                        header.hasAudioEncoder == true) =>
          _Described(stamp, _projector(file, header)),
        GgufRead() when file.name.isProjector => _Described(stamp, null),
        GgufRead(:final header) when _isModel(header) => _Described(
          stamp,
          _fromHeader(file, header, stamp),
        ),
        GgufRead() => _Described(stamp, null),
        GgufMalformed(:final reason) => _Described(
          stamp,
          file.unreadable(reason),
        ),
        GgufUnreadable(:final reason) => _Described.unstamped(
          file.unreadable(reason),
        ),
      };

  LocalProjector _projector(_ScannedFile file, GgufHeader header) {
    final fingerprint = fingerprintOf(
      sizeBytes: file.sizeBytes,
      identity: _headerBytes(file.name.path, header.headerByteLength),
    );
    final vision =
        header.hasVisionEncoder ??
        (header.visionProjectorType != null ? true : null);
    final audio =
        header.hasAudioEncoder ??
        (header.audioProjectorType != null ? true : null);
    final visionType =
        header.visionProjectorType ??
        (vision == true ? header.projectorType : null);
    // A plain merger emits a single row. DeepStack adds more paths.
    final plainMerger =
        visionType == 'qwen3vl_merger' &&
        switch (header.metadata['clip.vision.is_deepstack_layers']) {
          GgufArray(:final elements) => elements.every(
            (e) => e is GgufBool && !e.value,
          ),
          _ => false,
        };
    return LocalProjector(
      id: 'mmproj-$fingerprint',
      file: file.shards.first,
      displayName: header.name ?? file.name.stem,
      source: file.source,
      fingerprint: fingerprint,
      checkpoint: header.name,
      quantization:
          file.name.quantLabel ??
          QuantType.fromFileType(header.fileType)?.label,
      capabilities: ProjectorCapabilities(
        hasVisionEncoder: vision,
        hasAudioEncoder: audio,
        visionArchitecture: visionType,
        outputWidth: plainMerger
            ? header.tensors
                  .where((t) => t.name == 'mm.2.bias')
                  .firstOrNull
                  ?.dimensions
                  .singleOrNull
            : null,
        audioArchitecture:
            header.audioProjectorType ??
            (audio == true ? header.projectorType : null),
      ),
    );
  }

  /// Adapters and LoRAs name another `general.type`.
  static bool _isModel(GgufHeader header) =>
      (header.generalType ?? 'model') == 'model';

  LocalModel _fromHeader(
    _ScannedFile file,
    GgufHeader header,
    List<IndexedFile> stamp,
  ) {
    final quant = QuantType.fromFileType(header.fileType);
    final fingerprint = fingerprintOf(
      sizeBytes: file.sizeBytes,
      identity: _headerBytes(file.name.path, header.headerByteLength),
    );
    final displayName = header.name ?? file.name.stem;
    final id = localIdOf(
      name: displayName,
      quantLabel: quant?.label ?? file.name.quantLabel,
      fingerprint: fingerprint,
    );
    UnsupportedModel unsupported(UnsupportedReason reason) => UnsupportedModel(
      id: id,
      path: file.name.path,
      displayName: displayName,
      sizeBytes: file.sizeBytes,
      fingerprint: fingerprint,
      source: file.source,
      reason: reason,
    );

    if (file.shardsFound < file.name.shardCount) {
      return unsupported(
        ShardsMissing(found: file.shardsFound, expected: file.name.shardCount),
      );
    }
    final architecture = header.architecture;
    if (architecture == null || architecture.trim().isEmpty) {
      return unsupported(const MetadataMissing('general.architecture'));
    }
    final pooling = header.intValue('$architecture.pooling_type');
    if (notAChatModelPooling(pooling) case final notChat?) {
      return unsupported(notChat);
    }
    final fileType = header.fileType;
    if (fileType == null || fileType < 0) {
      return unsupported(const MetadataMissing('general.file_type'));
    }
    final contextLength = header.contextLength;
    if (contextLength == null || contextLength <= 0) {
      return unsupported(MetadataMissing('$architecture.context_length'));
    }
    final count = _parameterCount(file.name, header);
    if (count == null) {
      return unsupported(const HeaderUnreadable('Invalid or unreadable shard'));
    }
    final sampling = header.sampling;
    return ValidModel(
      id: id,
      files: stamp,
      displayName: displayName,
      fingerprint: fingerprint,
      source: file.source,
      checkpoint: header.name,
      resolution: profileFor(architecture, header.chatTemplate),
      architecture: ModelArchitecture.parse(architecture),
      embeddingWidth: header.embeddingLength,
      quant: quant ?? UnknownQuantization(fileType),
      contextLength: contextLength,
      parameterCount: header.intValue('general.parameter_count') ?? count,
      sampling: ModelSamplingDefaults(
        temperature: sampling.temperature,
        topK: sampling.topK,
        topP: sampling.topP,
        minP: sampling.minP,
        penaltyRepeat: sampling.penaltyRepeat,
        penaltyLastN: sampling.penaltyLastN,
      ),
    );
  }

  /// Shard indexes are zero-based in metadata and one-based on disk.
  int? _parameterCount(GgufFileName name, GgufHeader first) {
    bool consistent(GgufHeader header, int index) =>
        (header.splitCount ?? name.shardCount) == name.shardCount &&
        (header.splitIndex ?? index) == index &&
        (header.architecture ?? first.architecture) == first.architecture;

    if (!consistent(first, 0)) return null;
    var total = first.parameterCount;
    final paths = name.shardPaths;
    for (var index = 1; index < paths.length; index++) {
      final result = _reader.read(paths[index]);
      if (result is! GgufRead || !consistent(result.header, index)) return null;
      total += result.header.parameterCount;
    }
    return total;
  }

  List<int> _headerBytes(String path, int length) {
    final file = _fileSystem.file(path).openSync();
    try {
      return file.readSync(length);
    } finally {
      file.closeSync();
    }
  }
}

/// One walk's findings, by the path of each model's first file.
final class _Scan {
  const _Scan(this.described);

  final Map<String, _Described> described;

  List<LocalGguf> get models => [
    for (final found in described.values) ?found.model,
  ];
}

/// What a file was found to be, or null for a file that is not a model.
final class _Described {
  const _Described(this.stamp, this.model);

  /// Read without a stamp, so the next scan reads it again.
  const _Described.unstamped(this.model) : stamp = null;

  final List<IndexedFile>? stamp;
  final LocalGguf? model;

  _Described from(ScannedSource source) =>
      _Described(stamp, model?.withSource(source));
}

/// What the walk learned about a file before its header was read.
final class _ScannedFile {
  const _ScannedFile({
    required this.name,
    required this.shards,
    required this.source,
  });

  final GgufFileName name;
  final List<IndexedFile> shards;
  int get sizeBytes => shards.fold(0, (sum, file) => sum + file.size);
  int get shardsFound => shards.length;
  final ScannedSource source;

  UnsupportedModel? unreadable(String reason) {
    if (name.isProjector) return null;
    final fingerprint = fingerprintOf(
      sizeBytes: sizeBytes,
      identity: utf8.encode(name.path),
    );
    return UnsupportedModel(
      id: localIdOf(
        name: name.stem,
        quantLabel: name.quantLabel,
        fingerprint: fingerprint,
      ),
      path: name.path,
      displayName: name.stem,
      sizeBytes: sizeBytes,
      fingerprint: fingerprint,
      source: source,
      reason: HeaderUnreadable(reason),
    );
  }
}
