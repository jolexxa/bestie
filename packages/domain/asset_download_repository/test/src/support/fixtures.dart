import 'package:file/file.dart';
import 'package:gguf_io/testing.dart';

const qwen3Template =
    r"{{- '<|im_start|>assistant\n' }} "
    '{%- if enable_thinking is defined and enable_thinking is false %} '
    r"{{- '<think>\n\n</think>\n\n' }}{%- endif %}";

/// Writes a small but well-formed GGUF to [path].
void writeGguf(
  FileSystem fileSystem,
  String path, {
  String? architecture = 'qwen3',
  String? name = 'Qwen3 1.7B',
  int? fileType = 15,
  int? contextLength = 40960,
  String? chatTemplate = qwen3Template,
  Map<String, TestValue> extra = const {},
  int padding = 0,
}) {
  final writer = GgufFixture();
  if (architecture != null) {
    writer.put('general.architecture', TestValue.string(architecture));
  }
  if (name != null) writer.put('general.name', TestValue.string(name));
  if (fileType != null) {
    writer.put('general.file_type', TestValue.uint32(fileType));
  }
  if (contextLength != null && architecture != null) {
    writer.put('$architecture.context_length', TestValue.uint32(contextLength));
  }
  if (chatTemplate != null) {
    writer.put('tokenizer.chat_template', TestValue.string(chatTemplate));
  }
  extra.forEach(writer.put);
  writer.tensor('token_embd.weight', [16, 4]);
  fileSystem.file(path)
    ..createSync(recursive: true)
    ..writeAsBytesSync([...writer.build(), ...List.filled(padding, 0)]);
}
