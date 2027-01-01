part of 'sqlite_conversation_store.dart';

/// A revision is also the idempotency key for its exact contents.
final class _Write {
  _Write(this.change);

  final SessionChange change;
  SessionRevision get revision => change.revision;
  SessionIdentity get session => change.session;
  String? get expected => revision.sourceId ?? revision.parentId;

  late final _digest = sha256
      .convert(
        utf8.encode(
          jsonEncode([
            session.id,
            session.workingDirectory,
            session.createdAt.microsecondsSinceEpoch,
            change.updatedAt.microsecondsSinceEpoch,
            revision.primaryId,
            revision.parentId,
            revision.sourceId,
            revision.version,
            change.draft?.id,
            change.draft?.original.id,
            for (final operation in revision.changes) operation.toMap(),
            for (final entry in change.entries.values) entry.toMap(),
          ]),
        ),
      )
      .toString();

  Future<CommitResult> verify(_Transaction tx) async {
    final result = await tx.execute(
      'SELECT digest FROM revisions WHERE id = ?',
      [revision.id],
    );
    if (result.rows.isEmpty) return const RolledBack('No matching revision.');
    return result.rows.single.single == _digest
        ? const Committed()
        : const WriteConflict();
  }

  Future<CommitResult> apply(_Transaction tx) async {
    for (final op in revision.changes.whereType<PositionChanged>()) {
      if (op.agentId == revision.primaryId &&
          op.admission?.userEntryId != null &&
          (op != revision.changes.first ||
              op.admission!.preRevisionId != revision.parentId)) {
        return const WriteConflict();
      }
    }
    final current = await tx.execute(
      'SELECT s.id, s.primary_agent, s.selected, r.version '
      'FROM session s JOIN revisions r ON r.id = s.selected',
    );
    if (current.rows.isEmpty) {
      if (expected != null || revision.version != 0) {
        return const WriteConflict();
      }
    } else {
      final row = current.rows.single;
      if (row[0] != session.id || row[1] != revision.primaryId) {
        return const WriteConflict();
      }
      if (row[2] == revision.id) return verify(tx);
      if (row[2] != expected || row[3] != revision.version - 1) {
        return const WriteConflict();
      }
    }
    await tx.execute(
      'INSERT INTO revisions(id, version, parent, source, digest) '
      'VALUES(?,?,?,?,?)',
      [
        revision.id,
        revision.version,
        revision.parentId,
        revision.sourceId,
        _digest,
      ],
    );
    var index = 0;
    for (final operation in revision.changes) {
      await _place(tx, index++, operation);
    }
    final values = [
      change.updatedAt.microsecondsSinceEpoch,
      revision.id,
      change.draft?.id,
      change.draft?.original.id,
    ];
    final result = expected == null
        ? await tx.execute(
            'INSERT INTO session(updated, selected, draft_id, draft_admission, '
            'id, directory, primary_agent, created, singleton) '
            'VALUES(?,?,?,?,?,?,?,?,1)',
            [
              ...values,
              session.id,
              session.workingDirectory,
              revision.primaryId,
              session.createdAt.microsecondsSinceEpoch,
            ],
          )
        : await tx.execute(
            'UPDATE session SET updated=?, selected=?, draft_id=?, '
            'draft_admission=? WHERE selected=?',
            [...values, expected],
          );
    if (result.rowsAffected != 1) await tx.delegate.rollback();
    return const Committed();
  }

  Future<void> _place(
    _Transaction tx,
    int index,
    HistoryOperation operation,
  ) async {
    final body = operation.toJson();
    final inserted = await tx.execute(
      'INSERT INTO operations(id, agent, body) VALUES(?,?,?) '
      'ON CONFLICT(id) DO NOTHING',
      [operation.id, operation.agentId, body],
    );
    await tx.execute(
      'INSERT INTO changes(revision, ordinal, operation) VALUES(?,?,?)',
      [revision.id, index, operation.id],
    );
    if (inserted.rowsAffected == 0) {
      final saved = await tx.execute(
        'SELECT body FROM operations WHERE id=?',
        [operation.id],
      );
      if (revision.sourceId == null || saved.rows.single.single != body) {
        await tx.delegate.rollback();
      }
      return;
    }
    if (operation is! PositionChanged) return;
    var ordinal = 0;
    for (final entry in operation.entries) {
      final payload = change.entries[entry.id];
      if (payload != null) {
        await tx.execute(
          'INSERT INTO entries(agent,id,parent,evidence,body) '
          'VALUES(?,?,?,?,?)',
          [
            operation.agentId,
            entry.id,
            entry.parentId,
            entry.evidenceId,
            payload.toJson(),
          ],
        );
      }
      final result = await tx.execute(
        'INSERT INTO placements(operation,ordinal,entry) '
        'SELECT ?,?,id FROM entries WHERE agent=? AND id=? '
        'AND parent IS ? AND evidence IS ?',
        [
          operation.id,
          ordinal++,
          operation.agentId,
          entry.id,
          entry.parentId,
          entry.evidenceId,
        ],
      );
      if (result.rowsAffected != 1) await tx.delegate.rollback();
    }
  }
}
