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
  Future<int?> sizeOf(String path) async => _recordAt(path)?.length();

  /// The whole of what is at [path], or null when no record is there.
  Future<String?> textOf(String path) async => _recordAt(path)?.readAsString();

  /// The file at [path] when it is a record of a tool call: a file under the
  /// conversations, and not a directory or anything else.
  File? _recordAt(String path) {
    if (!_layout.contains(path)) return null;
    final file = _fileSystem.file(path);
    return file.existsSync() ? file : null;
  }
}
