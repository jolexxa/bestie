import 'dart:io';

import 'package:agentic_session/agentic_session.dart';
import 'package:conversation_protocol/conversation_protocol.dart';
import 'package:conversation_store/conversation_store.dart';
import 'package:sqlite3/sqlite3.dart';

/// Exercises the selected prompt and the unselected rows in a disposable store.
Future<void> main() async {
  final directory = await Directory.systemTemp.createTemp('bestie-branches-');
  try {
    final catalog = ConversationCatalog(directory: directory.path);
    final created = await catalog.create(
      SessionIdentity(
        id: 'example',
        workingDirectory: directory.path,
        createdAt: DateTime.utc(2027),
      ),
      primaryId: 'parent',
      revisionId: 'root',
    );
    if (created is! ConversationOpened) throw StateError('Create failed');
    final first = _Session(created);
    await first.ask('Investigate');
    await first.delegate('investigation', 'Find the cause', 'Isolated');
    await first.close();

    final second = await _Session.open(catalog);
    final patch = await second.ask('Patch it');
    await second.delegate('patch', 'Make a patch', 'Proposed a patch');
    final cut = await second.rewind();
    final retry = await second.ask('Patch it', draft: cut);
    if (retry.responseId == patch.responseId || !retry.retry) {
      throw StateError('Retry did not start a fresh response');
    }
    await second.rewind();
    await second.close();

    final third = await _Session.open(catalog);
    final draft = third.history.selected.value.draft!;
    final edited = await third.ask('Explain it first', draft: draft);
    if (edited.retry) throw StateError('Edit reused the patch input');
    await third.delegate('explanation', 'Explain', 'Explained the cause');
    await third.close();

    final last = await _Session.open(catalog);
    final revision = last.history.selected.value.revision;
    if (revision.assignments.containsKey('patch') ||
        revision.workers['alice']?.opens?.id != 'explanation' ||
        revision.waiting('parent').length != 1) {
      throw StateError('Wrong assignments or duplicate recovery');
    }
    await last.close();
    final db = sqlite3.open(
      '${directory.path}/example/session.db',
      mode: OpenMode.readOnly,
    );
    try {
      final patches = db.select(
        "SELECT id FROM entries WHERE body LIKE '%Proposed a patch%'",
      );
      if (patches.length != 1) throw StateError('Patch branch was lost');
    } finally {
      db.close();
    }
  } finally {
    await directory.delete(recursive: true);
  }
}

final class _Session {
  _Session(this.opening)
    : history = AgenticSession(store: opening.store, initial: opening.restored);

  final ConversationOpened opening;
  final AgenticSession history;

  static Future<_Session> open(ConversationCatalog catalog) async {
    final opened = await catalog.open('example');
    if (opened is! ConversationOpened) throw StateError('Reopen failed');
    return _Session(opened);
  }

  Future<void> close() async {
    if (!await history.close() || opening.close() is! ConversationClosed) {
      throw StateError('Failed to release the session');
    }
  }

  Future<RewindDraft> rewind() async {
    final result = await history.rewindTo(history.targets.last);
    if (result is! Rewound) throw StateError('Rewind failed');
    return result.draft;
  }

  Future<Turn> ask(String text, {RewindDraft? draft}) async {
    final result = await history.beginTurn(
      agentId: 'parent',
      draftId: draft?.id,
      messages: [_message(Role.user, text)],
    );
    if (result is! TurnAdmitted ||
        await result.turn.finish(HistoryOutcome.completed) is! Committed) {
      throw StateError('Parent turn failed');
    }
    return result.turn;
  }

  Future<void> delegate(String id, String request, String answer) async {
    final opened = await history.deliver(
      'alice',
      message: AgentMessage(
        from: 'parent',
        name: const AgentName('PARENT'),
        body: TextBody(request),
      ),
      targetAssignmentId: id,
      opens: WorkerAssignment(id: id, name: 'ALICE'),
    );
    if (opened is! Committed) throw StateError('Delegation refused');
    final result = await history.beginTurn(agentId: 'alice', assignmentId: id);
    if (result is! TurnAdmitted) throw StateError('Assignment refused');
    final prompt = history
        .journal('alice')
        .transcript
        .entries
        .expand((entry) => entry.blocks)
        .whereType<TranscriptParagraphBlock>()
        .map((block) => block.text)
        .join('\n');
    if (!prompt.contains(request) ||
        id == 'explanation' &&
            (!prompt.contains('Isolated') || prompt.contains('patch'))) {
      throw StateError('Unexpected worker context: $prompt');
    }
    final saved = await result.turn.finish(
      HistoryOutcome.completed,
      entries: [_message(Role.assistant, answer)],
    );
    if (saved is! Committed) throw StateError('Worker answer lost');
  }
}

MessageEntry _message(Role role, String text) {
  final id = TranscriptEntryId.v7();
  return MessageEntry(
    id: id.value.uuid,
    timestamp: DateTime.utc(2027),
    responseId: 0,
    entry: TranscriptEntry(
      id: id,
      role: role,
      blocks: [
        TranscriptParagraphBlock(id: TranscriptBlockId.v7(), text: text),
      ],
    ),
  );
}
