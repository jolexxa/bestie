import 'dart:io';

import 'package:agentic_session/agentic_session.dart';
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
    } finally {
      closed = created.close();
    }
    if (closed is! ConversationClosed) throw StateError('Close');
    final listing = await second.list();
    if (listing.summaries.single.id != 'sample') throw StateError('Listing');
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

Future<void> _expectBusy(ConversationCatalog catalog) async {
  if (await catalog.open('sample') is! ConversationBusy ||
      await catalog.clear('sample') is! ConversationBusy) {
    throw StateError('Concurrent ownership');
  }
}
