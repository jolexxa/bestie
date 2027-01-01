import 'package:agent_runtime_protocol/agent_runtime_protocol.dart'
    show TranscriptSummaryBlock;
import 'package:agentic_session/src/history/session_revision.dart';
import 'package:agentic_session/src/storage/conversation_store.dart';
import 'package:conversation_protocol/conversation_protocol.dart';
import 'package:uuid/uuid.dart';

/// A read of one agent at one committed revision. Holding it never grants
/// permission to act on a later selection.
final class AgentJournal implements AgentTranscript {
  AgentJournal(this._state, this.agentId, this._transcriptId);

  final SessionRestored _state;
  final TranscriptId _transcriptId;
  @override
  final String agentId;
  @override
  String get conversationId => _state.session.id;
  @override
  String get workingDirectory => _state.session.workingDirectory;
  @override
  DateTime get createdAt => _state.session.createdAt;
  @override
  DateTime get updatedAt => _state.updatedAt;

  AgentPosition? get position => _state.revision.positions[agentId];

  @override
  late final List<ConversationEntry> entries = List.unmodifiable(_project());

  /// Read the exact assignment, including an explicitly empty last attempt.
  List<ConversationEntry> assignmentEntries(String id, {bool answer = false}) {
    final steps = _state.revision.operations
        .whereType<PositionChanged>()
        .where(
          (step) => step.agentId == agentId && step.assignmentId == id,
        )
        .toList();
    final last = steps.lastOrNull;
    if (answer && last?.outcome != HistoryOutcome.completed) return const [];
    return [
      for (final step in steps)
        if (!answer || step.responseId == last?.responseId)
          for (final row in step.entries) _state.entries[row.id]!,
    ];
  }

  final _groups = <String, int>{};
  int group(String responseId) {
    final rows = entries;
    return _groups[responseId] ?? rows.length;
  }

  Iterable<ConversationEntry> _project() sync* {
    // The timeline's integer identifies a group within this projection.
    // Reused inputs take the group of the attempt that admitted them.
    final groups = _groups;
    for (final op in _state.revision.operations.whereType<PositionChanged>()) {
      if (op.agentId != agentId) continue;
      final response = op.responseId;
      final group = response == null
          ? null
          : groups.putIfAbsent(response, () => groups.length);
      for (final placement in op.entries) {
        final row = _state.entries[placement.id]!;
        yield switch (row) {
          MessageEntry() when group != null => row.copyWith(responseId: group),
          JobReportEntry() when group != null => row.copyWith(
            responseId: group,
          ),
          AgentMessageEntry() when group != null => row.copyWith(
            responseId: group,
          ),
          _ => row,
        };
      }
    }
  }

  @override
  late final ConversationTimeline timeline = foldTimeline(entries);
  @override
  bool get isEmpty => position?.headId == null;
  @override
  bool get hasFoldableHistory => transcript.hasFoldableEntries;

  @override
  late final Transcript transcript = Transcript(
    id: _transcriptId,
    revision: _state.revision.version,
    entries: promptEntries(entries),
  );

  static List<TranscriptEntry> promptEntries(
    Iterable<ConversationEntry> rows,
  ) => List.unmodifiable(rows.map(_asTranscript).nonNulls);

  static TranscriptEntry? _asTranscript(ConversationEntry entry) =>
      switch (entry) {
        MessageEntry(:final transcriptEntry) ||
        JobReportEntry(:final transcriptEntry) ||
        AgentMessageEntry(:final transcriptEntry) => transcriptEntry,
        CompactionEntry() => _checkpoint(entry),
        ModelNotificationEntry() ||
        ModelChangeEntry() ||
        NoticeEntry() ||
        JobRunningInBackgroundEntry() => null,
      };

  static TranscriptEntry _checkpoint(CompactionEntry checkpoint) {
    final key = UuidValue.fromString(checkpoint.id);
    return TranscriptEntry(
      id: TranscriptEntryId(key),
      role: Role.system,
      blocks: [
        TranscriptSummaryBlock(
          id: TranscriptBlockId(key),
          text: checkpoint.summary,
          retainedEntries: checkpoint.retainedEntries,
          tokensBefore: checkpoint.tokensBefore,
        ),
      ],
    );
  }
}
