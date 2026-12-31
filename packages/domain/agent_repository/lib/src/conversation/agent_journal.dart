import 'package:agent_repository/src/agent/agent_repository.dart';
import 'package:agent_repository/src/agent/follow_up_queue.dart';
import 'package:agent_repository/src/conversation/conversation_id.dart';
import 'package:agent_repository/src/conversation/conversation_store.dart';
import 'package:agent_repository/src/conversation/rewind_result.dart';
import 'package:agent_runtime_protocol/agent_runtime_protocol.dart';
import 'package:clock/clock.dart';
import 'package:conversation_protocol/conversation_protocol.dart';
import 'package:diagnostics/diagnostics.dart';
import 'package:intentions/intentions.dart';

/// The single place one agent's history changes, and the only writer to its
/// [ConversationStore] file.
///
/// Every mutation schedules a write, so history that exists in memory is
/// always on its way to disk; [flush] waits for what is outstanding. Writes
/// are serialized and coalesced, so a burst of appends costs one save carrying
/// the newest snapshot, and two saves of the same file never overlap.
@PartOf(AgentRepository)
final class AgentJournal implements AgentTranscript, SnapshotReader {
  AgentJournal._({
    required this.conversationId,
    required this.agentId,
    required this.workingDirectory,
    required this.createdAt,
    required DateTime updatedAt,
    required List<ConversationEntry> entries,
    required ConversationStore store,
  }) : _updatedAt = updatedAt,
       _entries = entries,
       _store = store;

  /// A fresh journal for [agentId]. Without [conversationId] it starts a new
  /// conversation with an independent identity.
  factory AgentJournal.fresh({
    required String agentId,
    required String workingDirectory,
    required ConversationStore store,
    String? conversationId,
  }) {
    final now = clock.now();
    return AgentJournal._(
      conversationId: conversationId ?? ConversationId.create(),
      agentId: agentId,
      workingDirectory: workingDirectory,
      createdAt: now,
      updatedAt: now,
      entries: [],
      store: store,
    );
  }

  /// Resumes from persisted [data].
  factory AgentJournal.fromSessionData(
    AgentSessionData data, {
    required ConversationStore store,
  }) => AgentJournal._(
    conversationId: data.conversationId,
    agentId: data.agentId,
    workingDirectory: data.workingDirectory,
    createdAt: data.createdAt,
    updatedAt: data.updatedAt,
    entries: [...data.entries],
    store: store,
  );

  @override
  final String conversationId;

  @override
  final String agentId;

  @override
  final String workingDirectory;

  @override
  final DateTime createdAt;

  @override
  DateTime get updatedAt => _updatedAt;
  DateTime _updatedAt;

  final ConversationStore _store;

  @override
  Future<ReadImageResult> read(ImageRef reference) =>
      _store.readImage(conversationId, reference);
  final List<ConversationEntry> _entries;
  final TranscriptId _transcriptId = TranscriptId.v7();

  /// Summary-checkpoint entries by [CompactionEntry] id.
  final Map<String, TranscriptEntry> _checkpoints = {};

  /// The writes scheduled so far, run one after another.
  Future<void> _writes = Future.value();

  /// Whether a write is already queued to pick up the newest snapshot.
  bool _writeQueued = false;

  @override
  List<ConversationEntry> get entries => List.unmodifiable(_entries);

  /// The entries, newest first, without copying them.
  Iterable<ConversationEntry> get newestFirst => _entries.reversed;

  @override
  Transcript get transcript {
    final entries = [
      for (final entry in _entries)
        switch (entry) {
          CompactionEntry(:final id, :final summary, :final retainedEntries) =>
            _checkpoints.putIfAbsent(
              id,
              () => _summaryCheckpoint(summary, retainedEntries),
            ),
          MessageEntry(:final transcriptEntry) ||
          JobReportEntry(:final transcriptEntry) ||
          AgentMessageEntry(:final transcriptEntry) ||
          ModelNotificationEntry(:final transcriptEntry) => transcriptEntry,
          ModelChangeEntry() ||
          NoticeEntry() ||
          JobRunningInBackgroundEntry() => null, // UI-only.
        },
    ].nonNulls.toList();
    return Transcript(
      id: _transcriptId,
      revision: entries.length,
      entries: entries,
    );
  }

  @override
  ConversationTimeline get timeline => foldTimeline(_entries);

  @override
  bool get isEmpty => _entries.isEmpty;

  @override
  bool get hasFoldableHistory => transcript.hasFoldableEntries;

  /// What a rewind to just before the user message [entryId] would cut, or
  /// null unless that message opened a turn.
  RewindPreview? previewRewind(String entryId) {
    final timeline = this.timeline;
    final row = timeline.items.indexWhere((item) => item.id == entryId);
    if (row < 0 || !timeline.opensTurn(row)) return null;
    final cut = _entries.sublist(
      _entries.indexWhere((entry) => entry.id == entryId),
    );
    final target = cut.first as MessageEntry;
    return RewindPreview(
      entryId: entryId,
      message: target.entry.blocks
          .whereType<TranscriptParagraphBlock>()
          .map((block) => block.text)
          .join(),
      toolCallIds: [
        for (final entry in cut.whereType<MessageEntry>())
          for (final block in entry.entry.toolCallBlocks) block.toolCall.id,
      ],
      followUps: [
        for (final entry in cut)
          ...switch (entry) {
            JobReportEntry(:final reports) => reports.map(
              JobReportFollowUp.new,
            ),
            AgentMessageEntry(:final messages) =>
              messages
                  .where((message) => message.name != WatchFollowUp.sender)
                  .map(AgentMessageFollowUp.new),
            _ => const <FollowUp>[],
          },
      ],
    );
  }

  // ── Mutation ──────────────────────────────────────────

  /// Appends one entry and schedules the write that durably records it.
  void append(ConversationEntry entry) {
    _entries.add(entry);
    _touch();
  }

  /// Coalesces consecutive model selections while preserving each resume.
  void recordModelChange(ModelChangeEntry entry) {
    if (_entries.lastOrNull case ModelChangeEntry(resumed: false)) {
      _entries.removeLast();
    }
    append(entry);
  }

  /// Cuts history back to just before the entry [entryId].
  void truncateBefore(String entryId) {
    final index = _entries.indexWhere((entry) => entry.id == entryId);
    if (index < 0) return;
    _entries.removeRange(index, _entries.length);
    _touch();
  }

  // ── Persistence ───────────────────────────────────────

  /// The persistable projection.
  AgentSessionData toSessionData() => AgentSessionData(
    conversationId: conversationId,
    agentId: agentId,
    workingDirectory: workingDirectory,
    createdAt: createdAt,
    updatedAt: updatedAt,
    entries: List.of(_entries),
  );

  /// Completes once every write scheduled so far has landed.
  Future<void> flush() => _writes;

  void _touch() {
    _updatedAt = DateTime.now();
    if (_writeQueued) return;
    _writeQueued = true;
    _writes = _writes.then((_) => _write());
  }

  /// Writes the snapshot as it stands now. Taking it here rather than when the
  /// write was scheduled is what lets a burst of mutations settle into one
  /// save. A failure is reported and dropped: the next write reattempts, and
  /// the chain must stay usable.
  Future<void> _write() async {
    _writeQueued = false;
    if (_entries.isEmpty) return;
    try {
      await _store.save(toSessionData());
    } on Object catch (error) {
      Diagnostics.log(
        'journal',
        'save failed for $conversationId/$agentId: $error',
      );
    }
  }

  static TranscriptEntry _summaryCheckpoint(
    String summary,
    int retainedEntries,
  ) => TranscriptEntry(
    id: TranscriptEntryId.v7(),
    role: Role.system,
    blocks: [
      TranscriptSummaryBlock(
        id: TranscriptBlockId.v7(),
        text: summary,
        retainedEntries: retainedEntries,
      ),
    ],
  );
}
