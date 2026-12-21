import 'package:engine_protocol/engine_protocol.dart';

/// Adjacent text belongs to one tokenizer input, even across template writes.
final class PromptBuffer {
  final _parts = <PromptPart>[];
  final _text = StringBuffer();

  void write(String value) => _text.write(value);

  void writeParts(
    Iterable<PromptPart> parts, {
    String Function(String)? escape,
  }) {
    for (final part in parts) {
      switch (part) {
        case PromptText(:final text):
          write(escape?.call(text) ?? text);
        case PromptImage():
          _flush();
          _parts.add(part);
      }
    }
  }

  void _flush() {
    if (_text.isEmpty) return;
    _parts.add(PromptText(_text.toString()));
    _text.clear();
  }

  List<PromptPart> finish() {
    _flush();
    return List.unmodifiable(_parts);
  }
}
