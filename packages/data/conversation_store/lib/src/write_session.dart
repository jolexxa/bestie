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
    final table = schema.revisions;
    final result = await tx
        .select(table.digest)
        .from(table)
        .where(table.id.equals(revision.id));
    if (result.isEmpty) return const RolledBack('No matching revision.');
    return result.single == _digest ? const Committed() : const WriteConflict();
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
    final root = schema.session;
    final current = await tx.select().from(root);
    if (current.isEmpty) {
      if (expected != null || revision.version != 0 || change.draft != null) {
        return const WriteConflict();
      }
    } else {
      final row = current.single;
      if (row.id != session.id || row.primaryAgent != revision.primaryId) {
        return const WriteConflict();
      }
      if (row.selected == revision.id) return verify(tx);
      if (row.selected != expected) return const WriteConflict();
      final table = schema.revisions;
      final version = await tx
          .select(table.version)
          .from(table)
          .where(table.id.equals(row.selected));
      if (version.single != revision.version - 1) return const WriteConflict();
    }
    await tx.insert(into: schema.revisions).values([
      schema.RevisionRow(
        id: revision.id,
        version: revision.version,
        parent: revision.parentId,
        source: revision.sourceId,
        digest: _digest,
      ),
    ]);
    var index = 0;
    for (final operation in revision.changes) {
      await _place(tx, index++, operation);
    }
    final updated = change.updatedAt.microsecondsSinceEpoch;
    final draft = change.draft;
    if (expected == null) {
      await tx.insert(into: root).values([
        schema.SessionRow(
          singleton: 1,
          id: session.id,
          directory: session.workingDirectory,
          primaryAgent: revision.primaryId,
          created: session.createdAt.microsecondsSinceEpoch,
          updated: updated,
          selected: revision.id,
          draftId: null,
          draftAdmission: null,
        ),
      ]);
    } else {
      final result = await tx
          .update(root)
          .set(
            root.updated.to(updated),
            root.selected.to(revision.id),
            root.draftId.to(draft?.id),
            root.draftAdmission.to(draft?.original.id),
          )
          .where(root.selected.equals(expected!))
          .returning();
      if (result.length != 1) await tx.delegate.rollback();
    }
    return const Committed();
  }

  Future<void> _place(
    _Transaction tx,
    int index,
    HistoryOperation operation,
  ) async {
    final body = operation.toJson();
    final table = schema.operations;
    final inserted = await tx
        .insert(into: table)
        .values([
          schema.OperationRow(
            id: operation.id,
            agent: operation.agentId,
            body: body,
          ),
        ])
        .onConflict([table.id])
        .doNothing()
        .returning();
    await tx.insert(into: schema.changes).values([
      schema.ChangeRow(
        revision: revision.id,
        ordinal: index,
        operation: operation.id,
      ),
    ]);
    if (inserted.isEmpty) {
      final saved = await tx
          .select(table.body)
          .from(table)
          .where(table.id.equals(operation.id));
      if (revision.sourceId == null || saved.single != body) {
        await tx.delegate.rollback();
      }
      return;
    }
    if (operation is! PositionChanged) return;
    var ordinal = 0;
    for (final entry in operation.entries) {
      final payload = change.entries[entry.id];
      if (payload != null) {
        await tx.insert(into: schema.entries).values([
          schema.EntryRow(
            agent: operation.agentId,
            id: entry.id,
            parent: entry.parentId,
            evidence: entry.evidenceId,
            body: payload.toJson(),
          ),
        ]);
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
