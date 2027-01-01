import 'dart:io';

import 'package:agentic_session/agentic_session.dart';
import 'package:conversation_protocol/conversation_protocol.dart';
import 'package:conversation_store/conversation_store.dart';
import 'package:sqlite3/sqlite3.dart';

Future<void> main() async {
  final temp = await Directory.systemTemp.createTemp('bestie-tree-');
  final path = '${temp.path}/session.db';
  try {
    await _write(path);
    await _reopen(path);
  } finally {
    await temp.delete(recursive: true);
  }
}

final _session = SessionIdentity(
  id: 'example',
  workingDirectory: '/workspace',
  createdAt: DateTime.utc(2027),
);

SessionChange _change(
  SessionRevision revision, {
  RewindDraft? draft,
  Iterable<ConversationEntry> entries = const [],
}) => SessionChange(
  session: _session,
  revision: revision,
  updatedAt: _session.createdAt,
  draft: draft,
  entries: entries,
);

Future<void> _write(String path) async {
  final db = sqlite3.open(path);
  try {
    final store = await SqliteConversationStore.initialize(db, _session.id);
    final root = SessionRevision(
      id: 'root',
      version: 0,
      primaryId: 'p',
      operations: [],
    );
    await _save(store, _change(root));
    final key = TranscriptEntryId.v7();
    final entry = MessageEntry(
      id: key.value.uuid,
      timestamp: _session.createdAt,
      responseId: 1,
      entry: TranscriptEntry(
        id: key,
        role: Role.user,
        blocks: [
          TranscriptParagraphBlock(
            id: TranscriptBlockId.v7(),
            text: 'Original',
          ),
        ],
      ),
    );
    final input = PositionChanged(
      id: 'admission',
      agentId: 'p',
      previousId: null,
      responseId: 'first',
      admission: Admission(preRevisionId: 'root', userEntryId: entry.id),
      entries: [HistoryEntry(id: entry.id, parentId: null)],
    );
    final attempt = root.append(id: 'attempt', operations: [input]);
    if (await store.commit(_change(attempt)) is! RolledBack) {
      throw StateError('Missing entry was accepted');
    }
    if (db.select('SELECT id FROM operations').isNotEmpty) {
      throw StateError('Partial operation survived rollback');
    }
    final change = _change(attempt, entries: [entry]);
    await _save(store, change);
    await _save(store, change);
    final plan = attempt.rewind(
      target: attempt.targets(openId: 'open', sessionId: _session.id).single,
      openId: 'open',
      sessionId: _session.id,
      revisionId: 'rewound',
      newId: () => 'fix',
    )!;
    await _save(
      store,
      _change(
        plan.revision,
        draft: RewindDraft(id: 'draft', original: plan.admission),
      ),
    );
    if (await store.reconcile(change) is! Committed) {
      throw StateError('Missing committed attempt');
    }
  } finally {
    db.close();
  }
}

Future<void> _save(ConversationStore store, SessionChange change) async {
  final result = await store.commit(change);
  if (result is! Committed) {
    throw StateError(result is CommitUnknown ? result.reason : '$result');
  }
}

Future<void> _reopen(String path) async {
  final db = sqlite3.open(path);
  try {
    final store = await SqliteConversationStore.initialize(db, _session.id);
    final restored = await store.read();
    if (restored is! SessionRestored ||
        restored.revision.operations.isNotEmpty ||
        restored.revision.version != 2 ||
        restored.draft?.original.id != 'admission' ||
        restored.entries.values.single is! MessageEntry) {
      throw StateError(
        restored is SessionUnreadable ? restored.reason : 'Bad restore',
      );
    }
    final retry = restored.draft!.original.retry(
      id: 'retry',
      responseId: 'second',
      revision: restored.revision,
    )!;
    final selected = restored.revision.append(
      id: 'retried',
      operations: [retry],
    );
    await _save(store, _change(selected));
    final result = await store.read();
    if (result is! SessionRestored ||
        result.revision.operations.single.id != 'retry' ||
        result.draft != null ||
        db.select('SELECT id FROM entries').length != 1 ||
        db.select('SELECT id FROM revisions').length != 4) {
      throw StateError('Retry duplicated or discarded saved history');
    }
  } finally {
    db.close();
  }
}
