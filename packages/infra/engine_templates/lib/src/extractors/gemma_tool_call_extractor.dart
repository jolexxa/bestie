import 'package:engine_templates/src/stream/tool_call_extractor.dart';
import 'package:tool_protocol/tool_protocol.dart';

/// Extracts tool calls from Gemma 4's structured format.
///
/// Handles the format:
/// ```text
/// call:function_name{key:<|"|>value<|"|>,key2:42}
/// ```
///
/// String values are delimited by `<|"|>`. Nested objects use `{...}`,
/// arrays use `[...]`, booleans are bare `true`/`false`, and numbers
/// are bare digits.
final class GemmaToolCallExtractor implements ToolCallExtractor {
  GemmaToolCallExtractor();

  static final _callPattern = RegExp(r'^call:(\w+)\{([\s\S]*)\}$');
  static const _stringDelimiter = '<|"|>';
  static const _delimiterLength = 5; // '<|"|>'.length

  int _callCounter = 0;

  @override
  List<ToolCall> extract(String text) {
    final trimmed = text.trim();
    if (trimmed.isEmpty) return const [];

    final match = _callPattern.firstMatch(trimmed);
    if (match == null) return const [];

    final name = match.group(1)!;
    final paramsBlock = match.group(2)!;
    final arguments = _parseMap(paramsBlock);
    if (arguments == null) return const [];

    return [
      ToolCallDefault(
        id: 'tool-call-${++_callCounter}',
        name: name,
        arguments: arguments,
      ),
    ];
  }

  /// Parses a comma-separated list of `key:value` pairs into a map.
  static Map<String, Object?>? _parseMap(String block) {
    if (block.trim().isEmpty) return {};
    final pairs = _splitAtTopLevel(block, ',');
    if (pairs == null) return null;
    final map = <String, Object?>{};

    for (final pair in pairs) {
      final trimmed = pair.trim();

      // Keys are bare identifiers, so the first colon separates the pair.
      final colonIndex = trimmed.indexOf(':');
      if (colonIndex <= 0) return null;
      final key = trimmed.substring(0, colonIndex).trim();
      if (map.containsKey(key)) return null;
      final value = _parseValue(trimmed.substring(colonIndex + 1));
      if (identical(value, _invalid)) return null;
      map[key] = value;
    }

    return map;
  }

  /// Splits [text] on [separator] only at the top level — outside `<|"|>`
  /// strings and at brace/bracket depth 0.
  static List<String>? _splitAtTopLevel(String text, String separator) {
    final parts = <String>[];
    var start = 0;
    final closers = <String>[];
    var inString = false;

    for (var i = 0; i < text.length; i++) {
      // Check for string delimiter start/end.
      if (i + _delimiterLength <= text.length &&
          text.substring(i, i + _delimiterLength) == _stringDelimiter) {
        inString = !inString;
        i += _delimiterLength - 1; // skip past delimiter
        continue;
      }

      if (inString) continue;

      final character = text[i];
      if (character == '{' || character == '[') {
        closers.add(character == '{' ? '}' : ']');
      } else if (character == '}' || character == ']') {
        if (closers.isEmpty || closers.removeLast() != character) return null;
      } else if (closers.isEmpty && text.startsWith(separator, i)) {
        parts.add(text.substring(start, i));
        start = i + separator.length;
        i += separator.length - 1;
      }
    }

    if (inString || closers.isNotEmpty) return null;
    parts.add(text.substring(start));
    return parts;
  }

  static const _invalid = Object();

  /// Parses a single value from Gemma's structured format.
  static Object? _parseValue(String raw) {
    final value = raw.trim();
    if (value.isEmpty) return _invalid;

    // String: <|"|>...<|"|>
    if (value.startsWith(_stringDelimiter) &&
        value.endsWith(_stringDelimiter) &&
        value.length >= _delimiterLength * 2) {
      return value.substring(
        _delimiterLength,
        value.length - _delimiterLength,
      );
    }

    // Nested object: {...}
    if (value.startsWith('{') && value.endsWith('}')) {
      final inner = value.substring(1, value.length - 1);
      return _parseMap(inner) ?? _invalid;
    }

    // Array: [...]
    if (value.startsWith('[') && value.endsWith(']')) {
      final inner = value.substring(1, value.length - 1);
      if (inner.trim().isEmpty) return <Object?>[];
      final items = _splitAtTopLevel(inner, ',');
      if (items == null) return _invalid;
      final parsed = items.map(_parseValue).toList();
      return parsed.contains(_invalid) ? _invalid : parsed;
    }

    // Boolean
    if (value == 'true') return true;
    if (value == 'false') return false;

    // Null
    if (value == 'null') return null;

    // Number
    final asInt = int.tryParse(value);
    if (asInt != null) return asInt;
    final asDouble = double.tryParse(value);
    if (asDouble != null) return asDouble.isFinite ? asDouble : _invalid;

    // Fallback: treat as bare string.
    return value;
  }
}
