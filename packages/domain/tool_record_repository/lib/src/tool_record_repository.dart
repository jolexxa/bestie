import 'package:intentions/intentions.dart';
import 'package:tool_output_store/tool_output_store.dart';

/// The text records tool calls leave at their output paths.
@repository
class ToolRecordRepository {
  const ToolRecordRepository({required ToolOutputStore outputs})
    : _outputs = outputs;

  final ToolOutputStore _outputs;

  /// How many bytes the record at [path] takes, or null when there is none.
  Future<int?> sizeOf(String path) => _outputs.sizeOf(path);

  /// The whole record at [path], or null when there is none.
  Future<String?> textOf(String path, {required int readableBytes}) =>
      _outputs.textOf(path, readableBytes: readableBytes);
}
