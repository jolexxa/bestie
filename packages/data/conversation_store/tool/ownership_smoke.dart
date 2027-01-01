import 'dart:io';

import 'package:agent_runtime_protocol/agent_runtime_protocol.dart'
    show ToolCallDefault;
import 'package:agentic_session/agentic_session.dart';
import 'package:conversation_protocol/conversation_protocol.dart';
import 'package:conversation_store/conversation_store.dart';

Future<void> main(List<String> args) async {
  if (args.isNotEmpty) {
    await _expectBusy(ConversationCatalog(directory: args.single));
    return;
  }
  final temp = await Directory.systemTemp.createTemp('bestie-lock-');
  final first = ConversationCatalog(directory: temp.path);
  final second = ConversationCatalog(directory: temp.path);
  try {
    final created = await first.create(
      SessionIdentity(
        id: 'sample',
        workingDirectory: temp.path,
        createdAt: DateTime.utc(2027),
      ),
      primaryId: 'primary',
      revisionId: 'root',
    );
    if (created is! ConversationOpened) throw StateError('Creation failed');
    final CloseConversationResult closed;
    try {
      await _expectBusy(second);
      final worker = await Process.run(Platform.resolvedExecutable, [
        if (Platform.script.path.endsWith('.dart'))
          Platform.script.toFilePath(),
        temp.path,
      ]);
      if (worker.exitCode != 0) throw StateError(worker.stderr.toString());
      await _expectBusy(second);
      await _leaveUnfinishedTurn(created);
    } finally {
      closed = created.close();
    }
    if (closed is! ConversationClosed) throw StateError('Close');
    final listing = await second.list();
    if (listing.summaries.single.id != 'sample') throw StateError('Listing');
    final repaired = await _checkRecovery(second);
    if (await _checkRecovery(first) != repaired) {
      throw StateError('Recovery repeated');
    }
    final deleted = await second.clearAll();
    if (!deleted.cleared.contains('sample')) throw StateError('Clear');
    if (await first.open('sample') is! ConversationAbsent) {
      throw StateError('Deletion lost');
    }
    if (Directory('${temp.path}/sample').existsSync()) {
      throw StateError('Recreated a deleted session');
    }
  } finally {
    await temp.delete(recursive: true);
  }
}

Future<void> _leaveUnfinishedTurn(ConversationOpened opened) async {
  final session = AgenticSession(store: opened.store, initial: opened.restored);
  final now = DateTime.utc(2027);
  MessageEntry row(Role role, List<TranscriptBlock> blocks) {
    final id = TranscriptEntryId.v7();
    return MessageEntry(
      id: id.value.uuid,
      timestamp: now,
      responseId: 0,
      entry: TranscriptEntry(id: id, role: role, blocks: blocks),
    );
  }

  final start = await session.beginTurn(
    agentId: 'primary',
    messages: [
      row(Role.user, [
        TranscriptParagraphBlock(id: TranscriptBlockId.v7(), text: 'start'),
      ]),
    ],
  );
  if (start is! TurnAdmitted) throw StateError('Admission failed');
  final step = await start.turn.seal([
    row(Role.assistant, [
      for (final id in ['missing', 'job'])
        TranscriptToolCallBlock(
          id: TranscriptBlockId.v7(),
          toolCall: ToolCallDefault(id: id, name: 'shell', arguments: const {}),
          stat: BlockStat(startedAt: now, endedAt: now),
        ),
    ]),
  ]);
  if (step is! Committed) throw StateError('Seal failed');
  final result = await start.turn.acknowledge(
    const ToolCallInBackground(
      callId: 'job',
      toolName: 'shell',
      content: 'submitted',
    ),
  );
  if (result is! Committed || !await session.close()) {
    throw StateError('Handoff failed');
  }
}

Future<String> _checkRecovery(ConversationCatalog catalog) async {
  final opened = await catalog.open('sample');
  if (opened is! ConversationOpened) throw StateError('Recovery refused');
  final CloseConversationResult closed;
  try {
    final state = opened.restored;
    final revision = state.revision;
    final pending = revision.waiting('primary').single as ReportDelivery;
    final replies = state.entries.values
        .whereType<MessageEntry>()
        .expand((row) => row.entry.toolResponseBlocks)
        .map((block) => block.response);
    if (revision.positions['primary']!.outcome != HistoryOutcome.interrupted ||
        replies.length != 2 ||
        replies.whereType<ToolCallCanceled>().single.callId != 'missing' ||
        replies.whereType<ToolCallInBackground>().single.callId != 'job' ||
        !pending.report.unknown ||
        pending.report.callId != 'job') {
      throw StateError('Incomplete recovery');
    }
  } finally {
    closed = opened.close();
  }
  if (closed is! ConversationClosed) throw StateError('Close');
  return opened.restored.revision.id;
}

Future<void> _expectBusy(ConversationCatalog catalog) async {
  if (await catalog.open('sample') is! ConversationBusy ||
      await catalog.clear('sample') is! ConversationBusy) {
    throw StateError('Concurrent ownership');
  }
}
