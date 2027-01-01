import 'dart:convert';

import 'package:meta/meta.dart';

/// A complete tool invocation requested by the model.
@immutable
final class CompletionToolCall {
  const CompletionToolCall({
    required this.id,
    required this.name,
    required this.rawArguments,
  });

  /// Provider-assigned id that the tool result must echo back.
  final String id;

  final String name;

  /// Only JSON objects are argument lists. A failed parse is distinct
  /// from the empty object accepted by zero-argument tools.
  Map<String, Object?>? get arguments {
    try {
      final value = jsonDecode(rawArguments);
      return value is Map<String, Object?> ? value : null;
    } on FormatException {
      return null;
    }
  }

  /// The argument text exactly as the model produced it.
  final String rawArguments;

  @override
  bool operator ==(Object other) =>
      other is CompletionToolCall &&
      other.id == id &&
      other.name == name &&
      other.rawArguments == rawArguments;

  @override
  int get hashCode => Object.hash(id, name, rawArguments);

  @override
  String toString() => 'CompletionToolCall($id, $name, $rawArguments)';
}
