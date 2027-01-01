import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:byte_codec/byte_codec.dart';
import 'package:file/file.dart';
import 'package:intentions/intentions.dart';
import 'package:shell_history_store/src/models/byte_record.dart';
import 'package:shell_history_store/src/models/history_tail.dart';
import 'package:shell_history_store/src/record_file.dart';
import 'package:terminal_screen/terminal_screen.dart';

/// Creates, opens, and measures the records shells leave behind, and puts the
/// end of one back on a terminal off the main isolate.
@dataSource
class ShellHistoryStore {
  ShellHistoryStore({
    required FileSystem fileSystem,
    String workingDirectory = '.',
  }) : _fileSystem = fileSystem,
       _workingDirectory = workingDirectory;

  final FileSystem _fileSystem;
  final String _workingDirectory;

  /// [path] spelled the way this filesystem spells it, whether or not
  /// anything is there.
  String pathOf(String path) => _fileSystem.file(_resolve(path)).absolute.path;

  /// Starts a recording at [path], creating parents and replacing whatever
  /// was there. The caller closes it.
  Future<RecordFile> create(String path) async {
    final file = _fileSystem.file(_resolve(path));
    await file.parent.create(recursive: true);
    return RecordFile.create(file);
  }

  /// Opens the recording at [path] to read, or null when no file is there.
  /// A file that is not a recording opens as one holding no records.
  Future<RecordFile?> open(String path, {int? readableBytes}) async {
    final resolved = _resolve(path);
    if (!await _isFile(resolved)) return null;
    return RecordFile.open(
      _fileSystem.file(resolved),
      readableBytes: readableBytes,
    );
  }

  /// Bytes the recording at [path] takes on disk, or null when no file is
  /// there.
  Future<int?> sizeOf(String path) async {
    final stat = await _fileSystem.stat(_resolve(path));
    return stat.type == FileSystemEntityType.file ? stat.size : null;
  }

  /// The end of the recording at [path] that [scrollbackBytes] can hold,
  /// drawn on a terminal of [rows] by [cols] off the main isolate, or null
  /// when no file is there.
  Future<ShellHistoryTail?> tail(
    String path, {
    required int rows,
    required int cols,
    required int scrollbackBytes,
    int? readableBytes,
  }) async {
    final resolved = _resolve(path);
    if (!await _isFile(resolved)) return null;
    final fileSystem = _fileSystem;
    return Isolate.run(
      () => _tailOf(
        fileSystem,
        resolved,
        rows,
        cols,
        scrollbackBytes,
        readableBytes,
      ),
    );
  }

  Future<bool> _isFile(String resolved) async =>
      (await _fileSystem.stat(resolved)).type == FileSystemEntityType.file;

  String _resolve(String path) => _fileSystem.path.isAbsolute(path)
      ? path
      : _fileSystem.path.normalize(
          _fileSystem.path.join(_workingDirectory, path),
        );
}

Future<ShellHistoryTail> _tailOf(
  FileSystem fileSystem,
  String path,
  int rows,
  int cols,
  int scrollbackBytes,
  int? readableBytes,
) async {
  final record = await RecordFile.open(
    fileSystem.file(path),
    readableBytes: readableBytes,
  );
  try {
    final limit = math.max(1, scrollbackBytes ~/ lineOverheadBytes);
    final offset = math.max(0, record.records - limit);
    return ShellHistoryTail(
      screen: Screen.fromAnsi(
        _ansiOf(await record.read(offset, limit)),
        rows: rows,
        cols: cols,
        scrollbackBytes: scrollbackBytes,
      ),
      totalLines: record.records,
      totalChars: record.chars,
      clippedAtStart: offset > 0,
    );
  } finally {
    await record.close();
  }
}

/// The bytes that draw [records] on a terminal: terminal input, for the same
/// parser that drew the output in the first place.
Uint8List _ansiOf(List<ByteRecord> records) {
  final out = ByteWriter(1 << 12);
  for (final record in records) {
    if (out.isNotEmpty) {
      out
        ..byte(0x0D)
        ..byte(0x0A);
    }
    penToAnsi(record.body, record.note, out);
  }
  return out.take();
}
