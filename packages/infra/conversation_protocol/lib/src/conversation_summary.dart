import 'package:intentions/intentions.dart';
import 'package:meta/meta.dart';

/// What a saved conversation looks like from the outside: enough to list it,
/// label it, and search it without holding the whole transcript.
@model
@immutable
final class ConversationSummary {
  const ConversationSummary({
    required this.id,
    required this.workingDirectory,
    required this.createdAt,
    required this.updatedAt,
    required this.firstUserMessage,
    required this.searchText,
  });

  final String id;
  final String workingDirectory;
  final DateTime createdAt;
  final DateTime updatedAt;

  /// The first thing the user said, or empty when they never said anything.
  final String firstUserMessage;

  /// Lowercased prose of the conversation: what the user and assistant said
  /// and any compaction summaries. Tool output and reasoning are left out.
  final String searchText;

  bool get hasUserMessage => firstUserMessage.isNotEmpty;
}
