import 'dart:convert';

import 'package:agentic_session/agentic_session.dart';
import 'package:conversation_protocol/conversation_protocol.dart';
import 'package:conversation_store/src/conversation_catalog.dart';
import 'package:conversation_store/src/migrations.dart';
import 'package:conversation_store/src/schema/tables.dart' as schema;
import 'package:crypto/crypto.dart';
import 'package:intentions/intentions.dart';
import 'package:raindrop/raindrop.dart';
import 'package:raindrop_sqlite/raindrop_sqlite.dart';
import 'package:sqlite3/common.dart';

part 'read_session.dart';
part 'write_session.dart';

/// Borrows a connection held under exclusive ownership of the saved ID.
@PartOf(ConversationCatalog)
final class SqliteConversationStore implements ConversationStore {
  const SqliteConversationStore(this._database, this.id);

  static Future<SqliteConversationStore> initialize(
    CommonDatabase connection,
    String id,
  ) async {
    final db = Raindrop(SQLiteDelegate(connection));
    await migrate(db, migrations);
    return SqliteConversationStore(db, id);
  }

  final Raindrop _database;
  final String id;

  @override
  Future<ReadSessionResult> read() async {
    try {
      return await _database.transaction((tx) => _Reader(tx).load(id));
    } on Object catch (error) {
      return SessionUnreadable(error.toString());
    }
  }

  @override
  Future<CommitResult> commit(SessionChange change) async {
    if (change.session.id != id) return const WriteConflict();
    try {
      final write = _Write(change);
      return await _database.transaction(write.apply);
    } on TransactionRollback {
      return const RolledBack('Inconsistent history.');
    } on Object catch (error) {
      return CommitUnknown(error.toString());
    }
  }

  @override
  Future<CommitResult> reconcile(SessionChange change) async {
    if (change.session.id != id) return const WriteConflict();
    try {
      return await _database.transaction(_Write(change).verify);
    } on Object catch (error) {
      return CommitUnknown(error.toString());
    }
  }
}

typedef _Transaction = RaindropExecutor<TransactionDelegate>;
