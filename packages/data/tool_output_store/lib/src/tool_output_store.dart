import 'dart:convert';
import 'dart:typed_data';

import 'package:conversation_protocol/conversation_protocol.dart';
import 'package:file/file.dart';
import 'package:intentions/intentions.dart';

/// Reads the files tool calls leave at their output paths, and nothing
/// outside the conversations they belong to.
@dataSource
class ToolOutputStore {
  const ToolOutputStore({
    required FileSystem fileSystem,
    required ConversationLayout layout,
  }) : _fileSystem = fileSystem,
       _layout = layout;

  final FileSystem _fileSystem;
  final ConversationLayout _layout;

  /// How many bytes are at [path], or null when no record is there.
  Future<int?> sizeOf(String path) async {
    try {
      return await _recordAt(path)?.length();
    } on FileSystemException {
      return null;
    }
  }

  /// Read only the bytes that were published with the selected evidence.
  Future<String?> textOf(String path, {required int readableBytes}) async {
    try {
      final file = _recordAt(path);
      if (file == null || readableBytes < 0) return null;
      final bytes = BytesBuilder(copy: false);
      await file.openRead(0, readableBytes).forEach(bytes.add);
      return bytes.length == readableBytes
          ? utf8.decode(bytes.takeBytes())
          : null;
    } on FileSystemException {
      return null;
    } on FormatException {
      return null;
    }
  }

  /// The file at [path] when it is a record of a tool call: a file under the
  /// conversations, and not a directory or anything else.
  File? _recordAt(String path) {
    if (!_layout.contains(path)) return null;
    final file = _fileSystem.file(path);
    if (_fileSystem.typeSync(path, followLinks: false) !=
        FileSystemEntityType.file) {
      return null;
    }
    for (
      var parent = file.parent;
      _layout.contains(parent.path);
      parent = parent.parent
    ) {
      if (_fileSystem.typeSync(parent.path, followLinks: false) !=
          FileSystemEntityType.directory) {
        return null;
      }
    }
    return file;
  }
}
