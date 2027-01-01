part of 'conversation_catalog.dart';

@model
sealed class OpenConversationResult {
  const OpenConversationResult();
}

@model
sealed class ClearConversationResult {
  const ClearConversationResult();
}

@model
final class ConversationCleared extends ClearConversationResult {
  const ConversationCleared();
}

@model
sealed class ConversationOpenFailure extends OpenConversationResult
    implements ClearConversationResult {
  const ConversationOpenFailure();
}

@model
final class ConversationBusy extends ConversationOpenFailure {
  const ConversationBusy();
}

@model
final class ConversationAbsent extends ConversationOpenFailure {
  const ConversationAbsent();
}

@model
final class ConversationUnavailable extends ConversationOpenFailure {
  const ConversationUnavailable(this.reason, {this.cleanup});

  final String reason;
  final ConversationCloseFailed? cleanup;
}

@model
sealed class CloseConversationResult {
  const CloseConversationResult();
}

@model
final class ConversationClosed extends CloseConversationResult {
  const ConversationClosed();
}

@model
final class ConversationCloseFailed extends CloseConversationResult {
  const ConversationCloseFailed._(this.reason, this._owner);

  final String reason;
  final _Owner _owner;

  CloseConversationResult retry() => _owner.close();
}

@model
final class ConversationOpened extends OpenConversationResult {
  const ConversationOpened._(this.store, this.restored, this._owner);

  final ConversationStore store;
  final SessionRestored restored;
  final _Owner _owner;

  ConversationSummary get summary => restored.summary;

  CloseConversationResult close() => _owner.close();
}

@model
final class ConversationListing {
  ConversationListing._(
    List<ConversationSummary> summaries,
    Map<String, ConversationOpenFailure> issues,
    this.failure,
  ) : summaries = List.unmodifiable(summaries),
      issues = Map.unmodifiable(issues);

  final List<ConversationSummary> summaries;
  final Map<String, ConversationOpenFailure> issues;
  final ConversationUnavailable? failure;
}

@model
final class ConversationClearance {
  ConversationClearance._(
    Set<String> cleared,
    Map<String, ConversationOpenFailure> issues,
    this.failure,
  ) : cleared = Set.unmodifiable(cleared),
      issues = Map.unmodifiable(issues);

  final Set<String> cleared;
  final Map<String, ConversationOpenFailure> issues;
  final ConversationUnavailable? failure;
}

extension SelectedSummary on SessionRestored {
  ConversationSummary get summary {
    final searchable = <String>[];
    String? first;
    for (final operation in revision.operations.whereType<PositionChanged>()) {
      if (operation.agentId != revision.primaryId) continue;
      for (final placement in operation.entries) {
        switch (entries[placement.id]) {
          case MessageEntry(:final entry)
              when entry.role == Role.user || entry.role == Role.assistant:
            final text = entry.blocks
                .whereType<TranscriptParagraphBlock>()
                .map((block) => block.text)
                .join('\n')
                .trim();
            if (text.isEmpty) continue;
            if (entry.role == Role.user) first ??= text;
            searchable.add(text);
          case CompactionEntry(:final summary):
            searchable.add(summary);
          default:
            continue;
        }
      }
    }
    return ConversationSummary(
      id: session.id,
      workingDirectory: session.workingDirectory,
      createdAt: session.createdAt,
      updatedAt: updatedAt,
      firstUserMessage: first ?? (draft == null ? '' : 'Draft'),
      searchText: searchable.join('\n').toLowerCase(),
    );
  }
}
