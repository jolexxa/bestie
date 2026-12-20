import 'dart:typed_data';

import 'package:file/file.dart';
import 'package:file/local.dart';
import 'package:gguf_io/src/gguf_header.dart';
import 'package:gguf_io/src/gguf_split.dart';
import 'package:gguf_io/src/gguf_value.dart';
import 'package:intentions/intentions.dart';

@model
sealed class GgufWriteResult {
  const GgufWriteResult();
}

@model
final class GgufWritten extends GgufWriteResult {
  const GgufWritten();
}

@model
final class GgufInvalidSplit extends GgufWriteResult {
  const GgufInvalidSplit();
}

@model
final class GgufWriteFailed extends GgufWriteResult {
  const GgufWriteFailed(this.message);

  final String message;
}

/// Produces a new shard from a verified source, preserving its tensor data.
@dataSource
class GgufWriter {
  const GgufWriter({FileSystem fileSystem = const LocalFileSystem()})
    : _fs = fileSystem;

  final FileSystem _fs;

  GgufWriteResult writeShard({
    required String source,
    required String destination,
    required GgufHeader header,
    required GgufSplit split,
  }) {
    final count = split.tensorCount;
    if (count == null ||
        count <= 0 ||
        count > 0x7fffffff ||
        split.index < 0 ||
        split.index >= split.count ||
        split.count > 0xffff) {
      return const GgufInvalidSplit();
    }
    final endian = header.isBigEndian ? Endian.big : Endian.little;
    final fields = {
      'split.no': ByteData(2)..setUint16(0, split.index, endian),
      'split.count': ByteData(2)..setUint16(0, split.count, endian),
      'split.tensors.count': ByteData(4)..setInt32(0, count, endian),
    };
    for (final MapEntry(:key, :value) in fields.entries) {
      final offset = header.splitOffsets[key];
      final type = value.lengthInBytes == 2
          ? GgufValueType.uint16
          : GgufValueType.int32;
      if (header.metadata[key]?.type != type ||
          offset == null ||
          offset < 24 ||
          offset + value.lengthInBytes > header.headerByteLength) {
        return const GgufInvalidSplit();
      }
    }

    try {
      final copy = _fs.file(source).copySync('$destination.part');
      final file = copy.openSync(mode: FileMode.append);
      try {
        for (final MapEntry(:key, :value) in fields.entries) {
          file
            ..setPositionSync(header.splitOffsets[key]!)
            ..writeFromSync(value.buffer.asUint8List());
        }
      } finally {
        file.closeSync();
      }
      copy.renameSync(destination);
      return const GgufWritten();
    } on FileSystemException catch (error) {
      return GgufWriteFailed(error.message);
    }
  }
}
