part of 'agent_session.dart';

/// Committed rows are folded once. Token events update only the live suffix.
final class _SessionProjection {
  _SessionProjection(
    this.journal,
    List<NoticeEntry> notices,
    SessionRestored selected,
  ) : prefix = foldTimeline(notices, prefix: journal.timeline) {
    _committedHeadline = _committedTexts.map(_snippetOf).nonNulls.firstOrNull;
    final held = selected.draft;
    if (held != null && journal.agentId == selected.revision.primaryId) {
      original = [
        for (final row in held.original.entries)
          if (selected.entries[row.id] case final MessageEntry message) message,
      ];
      draft = ComposerDraft(held.id, originalText(original));
    }
  }

  final AgentJournal journal;
  final ConversationTimeline prefix;
  List<MessageEntry> original = const [];
  ComposerDraft? draft;

  late final String? _committedHeadline;

  String? headline(_Phase phase) => switch (phase) {
    _InTurn(:final turn) =>
      turn.projector.turnEntries.reversed
              .expand(_spokenBy)
              .map(_snippetOf)
              .nonNulls
              .firstOrNull ??
          _committedHeadline,
    _ => _committedHeadline,
  };

  List<String> reasoning(_Phase phase) => switch (phase) {
    _InTurn(:final turn) => [
      for (final entry in turn.projector.turnEntries)
        if (entry.role == Role.assistant)
          for (final block in entry.blocks)
            if (block is TranscriptReasoningBlock) block.text,
    ],
    _ => const [],
  };

  ConversationTimeline timeline(_Phase phase, ModelCardTimelineItem? status) =>
      switch (phase) {
        _InTurn(:final turn) => turn.rows.timeline(prefix, status),
        _ => prefix.withSuffix([?status]),
      };

  ConversationState state(
    _Phase phase,
    ModelCardTimelineItem? status,
    TurnFailure? failure,
  ) {
    final rows = timeline(phase, status);
    return switch (phase) {
      _InTurn(:final turn) => TurnInProgress(
        timeline: rows,
        conversationPhase: ConversationPhase.turnInFlight,
        activity: turn.projector.activity,
        reasoningSnippet: reasoning(
          phase,
        ).reversed.map(_snippetOf).nonNulls.firstOrNull,
      ),
      _Admitting() => TurnInProgress(
        timeline: rows,
        conversationPhase: ConversationPhase.turnInFlight,
        activity: TurnActivity.thinking,
      ),
      _ => ConversationIdle(
        timeline: rows,
        conversationPhase: ConversationPhase.idle,
        failure: failure,
      ),
    };
  }

  static String originalText(Iterable<MessageEntry> entries) => entries
      .map(
        (entry) => entry.entry.blocks
            .whereType<TranscriptParagraphBlock>()
            .map((block) => block.text)
            .join(),
      )
      .join('\n');

  Iterable<String> get _committedTexts sync* {
    for (final entry in journal.entries.reversed) {
      switch (entry) {
        case MessageEntry(:final entry):
          yield* _spokenBy(entry);
        case AgentMessageEntry(:final messages):
          for (final message in messages.reversed) {
            if (message.body case TextBody(:final text)) yield text;
          }
        case _:
          break;
      }
    }
  }

  static Iterable<String> _spokenBy(TranscriptEntry entry) sync* {
    if (entry.role != Role.assistant) return;
    for (final block in entry.blocks.reversed) {
      switch (block) {
        case TranscriptReasoningBlock(:final text) ||
            TranscriptParagraphBlock(:final text):
          yield text;
        case _:
          break;
      }
    }
  }

  static String? _snippetOf(String block) {
    final line = StringBuffer();
    for (final word in _word.allMatches(block)) {
      if (line.isNotEmpty) line.write(' ');
      line.write(word[0]);
      if (line.length > _reasoningSnippetMaxChars) {
        return '${line.toString().substring(0, _reasoningSnippetMaxChars)}…';
      }
    }
    return line.isEmpty ? null : line.toString();
  }
}

/// Max characters shown in the live reasoning snippet before eliding.
const _reasoningSnippetMaxChars = 120;

final _word = RegExp(r'\S+');
