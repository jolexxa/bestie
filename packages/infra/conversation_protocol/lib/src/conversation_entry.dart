import 'package:agent_runtime_protocol/agent_runtime_protocol.dart';
import 'package:conversation_protocol/src/agent_message.dart';
import 'package:conversation_protocol/src/job_report.dart';
import 'package:dart_mappable/dart_mappable.dart';
import 'package:intentions/intentions.dart';
import 'package:tool_protocol/tool_protocol.dart';
import 'package:uuid/uuid.dart';

part 'conversation_entry.mapper.dart';

/// One element of the single persisted conversation collection.
@model
@MappableClass(discriminatorKey: 'kind')
sealed class ConversationEntry with ConversationEntryMappable {
  const ConversationEntry({required this.id, required this.timestamp});

  final String id;
  final DateTime timestamp;
}

@model
@MappableEnum()
enum MessageOrigin { written, spoken }

/// A user / assistant / tool turn-entry.
@model
@MappableClass(discriminatorValue: 'message')
final class MessageEntry extends ConversationEntry with MessageEntryMappable {
  const MessageEntry({
    required super.id,
    required super.timestamp,
    required this.entry,
    required this.responseId,
    this.origin = MessageOrigin.written,
  });

  /// The authoritative transcript entry; `entry.role` drives whether this is
  /// a user, assistant, or tool row.
  final TranscriptEntry entry;
  final MessageOrigin origin;

  /// Speech provenance belongs in the model input. The journal and chat
  /// retain the user's original words and block identities.
  TranscriptEntry get transcriptEntry {
    if (origin != MessageOrigin.spoken || entry.role != Role.user) return entry;
    if (entry.blocks case [
      final TranscriptParagraphBlock words,
      ...final rest,
    ]) {
      return entry.copyWith(
        blocks: [
          words.copyWith(text: '[spoken] ${words.text}'),
          ...rest,
        ],
      );
    }
    return entry;
  }

  /// Groups the entries of a single logical turn into one chat row.
  final int responseId;
}

extension AnswerEntries on List<ConversationEntry> {
  Iterable<TranscriptParagraphBlock> get answerParagraphs {
    for (final row in reversed) {
      if (row is MessageEntry && row.entry.role == Role.assistant) {
        return row.entry.blocks.whereType<TranscriptParagraphBlock>().where(
          (block) => block.text.trim().isNotEmpty,
        );
      }
    }
    return const [];
  }
}

extension ReadableBlock on TranscriptBlock {
  int tokensIn(String text) =>
      stat?.tokenCount ?? text.length ~/ estimatedCharactersPerToken;
}

/// A UI-only system notice (welcome / reset lines).
@model
@MappableClass(discriminatorValue: 'notice')
final class NoticeEntry extends ConversationEntry with NoticeEntryMappable {
  const NoticeEntry({
    required super.id,
    required super.timestamp,
    required this.text,
  });

  final String text;
}

/// A passive Bestie update admitted alongside a regular submission.
@model
@MappableClass(discriminatorValue: 'model_notification')
final class ModelNotificationEntry extends ConversationEntry
    with ModelNotificationEntryMappable {
  const ModelNotificationEntry({
    required super.id,
    required super.timestamp,
    required this.text,
  });

  final String text;

  TranscriptEntry get transcriptEntry => _automatedMessage(
    id,
    '<bestie_notification>\n$text\n</bestie_notification>',
    includeInSummary: false,
  );
}

/// A model load/swap, denormalized to baked strings.
@model
@MappableClass(discriminatorValue: 'model_change')
final class ModelChangeEntry extends ConversationEntry
    with ModelChangeEntryMappable {
  const ModelChangeEntry({
    required super.id,
    required super.timestamp,
    required this.modelId,
    required this.displayName,
    required this.contextSize,
    this.provider = legacyModelProvider,
    this.resumed = false,
  });

  /// The provider recorded for entries persisted before models were served
  /// remotely; those all ran on the local backend.
  static const legacyModelProvider = 'local';

  final String modelId;
  final String displayName;
  final int contextSize;

  final bool resumed;

  /// Who served the model (e.g. `"OpenRouter"`).
  final String provider;
}

/// A rolling-compaction fold.
@model
@MappableClass(discriminatorValue: 'compaction')
final class CompactionEntry extends ConversationEntry
    with CompactionEntryMappable {
  const CompactionEntry({
    required super.id,
    required super.timestamp,
    required this.summary,
    required this.tokensBefore,
    this.retainedEntries = 0,
  });

  /// Trailing messages before the checkpoint that still need an answer.
  final int retainedEntries;

  /// The rolling memory note shown to the model in place of the folded prefix.
  final String summary;

  /// Real prefix-token cost of everything folded into this summary, for the
  /// user-visible "compacted ~N tokens" affordance.
  final int tokensBefore;
}

/// A coalesced batch of completed background jobs delivered to one agent.
@model
@MappableClass(discriminatorValue: 'job_report')
final class JobReportEntry extends ConversationEntry
    with JobReportEntryMappable {
  const JobReportEntry({
    required super.id,
    required super.timestamp,
    required this.responseId,
    required this.reports,
  });

  final int responseId;
  final List<DeliveredJobReport> reports;

  /// Transcript entry for this job report entry.
  TranscriptEntry get transcriptEntry =>
      _automatedMessage(id, composeJobReportText(reports));
}

/// A coalesced batch of messages from other agents delivered to one agent.
@model
@MappableClass(discriminatorValue: 'agent_message')
final class AgentMessageEntry extends ConversationEntry
    with AgentMessageEntryMappable {
  const AgentMessageEntry({
    required super.id,
    required super.timestamp,
    required this.responseId,
    required this.messages,
  });

  final int responseId;
  final List<AgentMessage> messages;

  /// Transcript entry for this agent message entry.
  TranscriptEntry get transcriptEntry =>
      _automatedMessage(id, composeAgentMessageText(messages));
}

/// A UI-only row for one call whose work carried on after it answered.
@model
@MappableClass(discriminatorValue: 'job_running_in_background')
final class JobRunningInBackgroundEntry extends ConversationEntry
    with JobRunningInBackgroundEntryMappable {
  const JobRunningInBackgroundEntry({
    required super.id,
    required super.timestamp,
    required this.job,
  });

  final JobRunningInBackground job;
}

TranscriptEntry _automatedMessage(
  String id,
  String text, {
  bool includeInSummary = true,
}) {
  final uuid = UuidValue.fromString(id);
  return TranscriptEntry(
    id: TranscriptEntryId(uuid),
    role: Role.user,
    includeInSummary: includeInSummary,
    blocks: [
      TranscriptParagraphBlock(id: TranscriptBlockId(uuid), text: text),
    ],
  );
}
