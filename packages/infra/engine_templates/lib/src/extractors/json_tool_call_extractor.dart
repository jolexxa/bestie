import 'dart:convert';

import 'package:engine_templates/src/stream/tool_call_extractor.dart';
import 'package:engine_templates/src/utils/json_brace_utils.dart';
import 'package:tool_protocol/tool_protocol.dart';

/// Reads a complete JSON array or sequence of call objects. A malformed
/// member invalidates the entire frame, including any complete prefix.
final class JsonToolCallExtractor implements ToolCallExtractor {
  static final _fence = RegExp(r'^```(?:json)?\s*([\s\S]*?)```$');
  int _callCounter = 0;

  @override
  List<ToolCall> extract(String text) {
    final trimmed = text.trim();
    final body = _fence.firstMatch(trimmed)?.group(1) ?? trimmed;
    final calls = <ToolCall>[];
    final ids = <String>{};
    try {
      for (final item in _objects(body.trim())) {
        if (item is! Map<String, Object?>) return const [];
        final call = _parse(item);
        if (call == null || !ids.add(call.id)) return const [];
        calls.add(call);
      }
    } on FormatException {
      return const [];
    }
    return calls;
  }

  static Iterable<Object?> _objects(String body) sync* {
    if (body.startsWith('[')) {
      yield* jsonDecode(body) as List<Object?>;
      return;
    }
    var offset = 0;
    while (offset < body.length) {
      final end = body[offset] == '{' ? findMatchingBrace(body, offset) : null;
      if (end == null) {
        yield null;
        return;
      }
      yield jsonDecode(body.substring(offset, end + 1));
      offset = end + 1;
      while (offset < body.length && body[offset].trim().isEmpty) {
        offset++;
      }
    }
  }

  ToolCall? _parse(Map<String, Object?> item) {
    final nested = item.containsKey('function');
    if (nested &&
        (item.containsKey('name') ||
            item.containsKey('arguments') ||
            item.containsKey('parameters'))) {
      return null;
    }
    final function = nested ? item['function'] : item;
    if (function is! Map<String, Object?>) return null;
    final name = function['name'];
    if (name is! String || name.trim().isEmpty) return null;
    if (function.containsKey('arguments') ==
        function.containsKey('parameters')) {
      return null;
    }
    final raw = function['arguments'] ?? function['parameters'];
    final arguments = raw is String ? jsonDecode(raw) : raw;
    if (arguments is! Map<String, Object?>) return null;
    if (nested && item.containsKey('id') && function.containsKey('id')) {
      return null;
    }
    final id = item.containsKey('id')
        ? item['id']
        : function.containsKey('id')
        ? function['id']
        : 'tool-call-${++_callCounter}';
    if (id is! String || id.trim().isEmpty) return null;
    return ToolCallDefault(id: id, name: name, arguments: arguments);
  }
}
