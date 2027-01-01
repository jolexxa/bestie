part of 'sqlite_conversation_store.dart';

const _selected = '''
WITH RECURSIVE lineage(id, parent, version) AS (
  SELECT id, parent, version FROM revisions WHERE id = ?
  UNION ALL
  SELECT r.id, r.parent, r.version FROM revisions r
  JOIN lineage l ON r.id = l.parent AND r.version < l.version
), selected AS (
  SELECT l.version, c.ordinal, c.operation FROM changes c
  JOIN lineage l ON l.id = c.revision
)
''';

final class _Reader {
  const _Reader(this.tx);
  final _Transaction tx;

  Future<ReadSessionResult> load(String id) async {
    final result = await tx.select().from(schema.session);
    if (result.isEmpty) return const SessionMissing();
    final row = result.single;
    if (row.id != id) return const SessionUnreadable('Session ID mismatch.');
    final selected = row.selected;
    final revisions = schema.revisions;
    final revision =
        (await tx.select().from(revisions).where(revisions.id.equals(selected)))
            .single;
    final changes = await tx.execute(
      '${_selected}SELECT o.id, o.body FROM selected s '
      'JOIN operations o ON o.id=s.operation ORDER BY s.version, s.ordinal',
      [selected],
    );
    final operations = <HistoryOperation>[];
    final seen = <String>{};
    final positions = <String, String>{};
    final heads = <String, String>{};
    for (final record in changes.rows) {
      final operation = _decode(record);
      if (!operation.references.every(seen.contains) ||
          !seen.add(operation.id)) {
        return const SessionUnreadable('Invalid operation dependency.');
      }
      if (operation is PositionChanged) {
        final agent = operation.agentId;
        if (operation.previousId != positions[agent]) {
          return const SessionUnreadable('Invalid position.');
        }
        positions[agent] = operation.id;
        for (final entry in operation.entries) {
          if (entry.parentId != heads[agent]) {
            return const SessionUnreadable('Invalid entry parent.');
          }
          heads[agent] = entry.id;
        }
      }
      operations.add(operation);
    }
    final draft = await _draft(row.draftId, row.draftAdmission);
    final entries = await _entries(selected, draft);
    for (final position in [
      ...operations,
      ?draft?.original,
    ].whereType<PositionChanged>()) {
      if (position.entries.any((entry) => !entries.containsKey(entry.id))) {
        return const SessionUnreadable('Missing selected entry.');
      }
    }
    return SessionRestored(
      session: SessionIdentity(
        id: id,
        workingDirectory: row.directory,
        createdAt: DateTime.fromMicrosecondsSinceEpoch(row.created),
      ),
      updatedAt: DateTime.fromMicrosecondsSinceEpoch(row.updated),
      revision: SessionRevision(
        id: selected,
        primaryId: row.primaryAgent,
        version: revision.version,
        parentId: revision.parent,
        sourceId: revision.source,
        operations: operations,
      ),
      draft: draft,
      entries: entries,
    );
  }

  HistoryOperation _decode(List<Object?> row) {
    final op = HistoryOperationMapper.fromJson(row[1]! as String);
    if (op.id != row.first) {
      throw const FormatException('Operation ID mismatch.');
    }
    return op;
  }

  Future<RewindDraft?> _draft(String? id, String? original) async {
    if (id == null) return null;
    final table = schema.operations;
    final rows = await tx
        .select()
        .from(table)
        .where(table.id.equals(original!));
    final row = rows.single;
    final admission = _decode([row.id, row.body]) as PositionChanged;
    if (admission.admission?.userEntryId == null) {
      throw const FormatException('Missing original prompt.');
    }
    return RewindDraft(id: id, original: admission);
  }

  Future<Map<String, ConversationEntry>> _entries(
    String id,
    RewindDraft? draft,
  ) async {
    final rows = await tx.execute(
      '${_selected}SELECT e.id, e.body FROM entries e '
      'JOIN placements p ON e.id = p.entry WHERE p.operation IN '
      '(SELECT operation FROM selected UNION ALL SELECT ?)',
      [id, draft?.original.id],
    );
    final entries = <String, ConversationEntry>{};
    for (final row in rows.rows) {
      final entry = ConversationEntryMapper.fromJson(row[1]! as String);
      if (entry.id != row.first) {
        throw const FormatException('Entry ID mismatch.');
      }
      entries[entry.id] = entry;
    }
    return entries;
  }
}
