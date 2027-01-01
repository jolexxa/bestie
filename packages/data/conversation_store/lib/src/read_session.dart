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
    final result = await tx.execute(
      'SELECT s.id, s.directory, s.primary_agent, s.created, s.updated, '
      's.selected, s.draft_id, s.draft_admission, r.version, '
      'r.parent, r.source '
      'FROM session s JOIN revisions r ON s.selected = r.id',
    );
    if (result.rows.isEmpty) return const SessionMissing();
    final row = result.rows.single;
    if (row[0] != id) return const SessionUnreadable('Session ID mismatch.');
    final selected = row[5]! as String;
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
    final draft = await _draft(row[6] as String?, row[7] as String?);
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
        workingDirectory: row[1]! as String,
        createdAt: DateTime.fromMicrosecondsSinceEpoch(row[3]! as int),
      ),
      updatedAt: DateTime.fromMicrosecondsSinceEpoch(row[4]! as int),
      revision: SessionRevision(
        id: selected,
        primaryId: row[2]! as String,
        version: row[8]! as int,
        parentId: row[9] as String?,
        sourceId: row[10] as String?,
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
    final rows = await tx.execute(
      'SELECT id, body FROM operations WHERE id = ?',
      [original],
    );
    final admission = _decode(rows.rows.single) as PositionChanged;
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
