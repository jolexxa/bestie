import 'package:agentic_session/src/history/session_revision.dart';
import 'package:conversation_protocol/conversation_protocol.dart';

/// A store is bound to one saved session for the lifetime of its open.
abstract interface class ConversationStore {
  Future<ReadSessionResult> read();
  Future<CommitResult> commit(SessionChange change);
  Future<CommitResult> reconcile(SessionChange change);
}

/// The original admission remains reachable while its draft is being edited.
final class RewindDraft {
  const RewindDraft({required this.id, required this.original});

  final String id;
  final PositionChanged original;
}

final class SessionIdentity {
  const SessionIdentity({
    required this.id,
    required this.workingDirectory,
    required this.createdAt,
  });

  final String id;
  final String workingDirectory;
  final DateTime createdAt;
}

/// One write contains only the new payloads. Reused entries are references.
final class SessionChange {
  SessionChange({
    required this.session,
    required this.revision,
    required this.updatedAt,
    this.draft,
    Iterable<ConversationEntry> entries = const [],
  }) : entries = Map.unmodifiable({for (final row in entries) row.id: row});

  final SessionIdentity session;
  final SessionRevision revision;
  final DateTime updatedAt;
  final RewindDraft? draft;
  final Map<String, ConversationEntry> entries;
}

sealed class ReadSessionResult {
  const ReadSessionResult();
}

final class SessionMissing extends ReadSessionResult {
  const SessionMissing();
}

final class SessionUnreadable extends ReadSessionResult {
  const SessionUnreadable(this.reason);
  final String reason;
}

final class SessionRestored extends ReadSessionResult {
  SessionRestored({
    required this.session,
    required this.revision,
    required this.updatedAt,
    required this.draft,
    required Map<String, ConversationEntry> entries,
  }) : entries = Map.unmodifiable(entries);

  final SessionIdentity session;
  final SessionRevision revision;
  final DateTime updatedAt;
  final RewindDraft? draft;
  final Map<String, ConversationEntry> entries;
}

sealed class CommitResult {
  const CommitResult({this.recovery});

  /// Completion of this exact write when its caller must retain ownership.
  final Future<CommitResult>? recovery;
}

final class Committed extends CommitResult {
  const Committed();
}

final class WriteConflict extends CommitResult {
  const WriteConflict();
}

final class RolledBack extends CommitResult {
  const RolledBack(this.reason, {super.recovery});
  final String reason;
}

final class CommitUnknown extends CommitResult {
  const CommitUnknown(this.reason, {super.recovery});
  final String reason;
}

extension WriteSettlement on Future<CommitResult> {
  /// Wait across retries only while holding ownership of the operation.
  Future<CommitResult> settledWrite() async {
    final result = await this;
    return result.recovery ?? result;
  }
}

/// Creation and reopening are separate operations. Loading a deleted session
/// must never create an empty replacement with the same ID.
extension SessionCreation on ConversationStore {
  Future<ReadSessionResult> create({
    required SessionIdentity session,
    required String rootId,
    required String primaryId,
  }) async {
    final current = await read();
    if (current is! SessionMissing) {
      return current is SessionUnreadable
          ? current
          : const SessionUnreadable('Session already exists.');
    }
    final root = SessionRevision(
      id: rootId,
      primaryId: primaryId,
      version: 0,
      operations: const [],
    );
    final change = SessionChange(
      session: session,
      revision: root,
      updatedAt: session.createdAt,
    );
    final attempt = await commit(change);
    final result = attempt is CommitUnknown ? await reconcile(change) : attempt;
    return switch (result) {
      Committed() => SessionRestored(
        session: session,
        revision: root,
        updatedAt: session.createdAt,
        draft: null,
        entries: const {},
      ),
      WriteConflict() => const SessionUnreadable('Conflicting session root.'),
      CommitUnknown(:final reason) ||
      RolledBack(:final reason) => SessionUnreadable(reason),
    };
  }
}
