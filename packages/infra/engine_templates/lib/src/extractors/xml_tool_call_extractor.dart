import 'package:engine_templates/src/stream/tool_call_extractor.dart';
import 'package:tool_protocol/tool_protocol.dart';

/// Extracts tool calls from XML-formatted text (Qwen3-Coder style).
///
/// Handles the format:
/// ```xml
/// <function=function_name>
/// <parameter=param_name>
/// value
/// </parameter>
/// </function>
/// ```
final class XmlToolCallExtractor implements ToolCallExtractor {
  XmlToolCallExtractor();

  static final _functionRegex = RegExp(
    r'<function=([^<>]*)>([\s\S]*?)</function>',
  );

  static final _parameterRegex = RegExp(
    r'<parameter=([^<>]*)>\n?([\s\S]*?)\n?</parameter>',
  );

  @override
  List<ToolCall> extract(String text) {
    final matches = _functionRegex.allMatches(text);
    if (matches.isEmpty) return const [];

    final calls = <ToolCall>[];

    var offset = 0;
    for (final match in matches) {
      if (text.substring(offset, match.start).trim().isNotEmpty) {
        return const [];
      }
      offset = match.end;
      final name = match.group(1)?.trim();
      if (name == null || name.isEmpty) return const [];

      final body = match.group(2) ?? '';
      final arguments = <String, Object?>{};

      var cursor = 0;
      for (final paramMatch in _parameterRegex.allMatches(body)) {
        if (body.substring(cursor, paramMatch.start).trim().isNotEmpty) {
          return const [];
        }
        cursor = paramMatch.end;
        final paramName = paramMatch.group(1)?.trim();
        if (paramName == null ||
            paramName.isEmpty ||
            arguments.containsKey(paramName)) {
          return const [];
        }

        var value = paramMatch.group(2) ?? '';
        if (value.contains('<parameter=') || value.contains('<function=')) {
          return const [];
        }
        // Strip leading/trailing newlines per Jinja convention.
        if (value.startsWith('\n')) value = value.substring(1);
        if (value.endsWith('\n')) {
          value = value.substring(0, value.length - 1);
        }

        arguments[paramName] = value;
      }

      if (body.substring(cursor).trim().isNotEmpty) return const [];
      calls.add(
        ToolCallDefault(
          id: 'tool-call-${++_callCounter}',
          name: name,
          arguments: arguments,
        ),
      );
    }

    return text.substring(offset).trim().isEmpty ? calls : const [];
  }

  int _callCounter = 0;
}
