import 'package:agentic_session/agentic_session.dart';
import 'package:clock/clock.dart';
import 'package:conversation_protocol/conversation_protocol.dart';
import 'package:conversation_store/src/migrations.dart';
import 'package:conversation_store/src/session_path.dart';
import 'package:conversation_store/src/sqlite_conversation_store.dart';
import 'package:file/file.dart';
import 'package:file/local.dart';
import 'package:intentions/intentions.dart';
import 'package:sqlite3/common.dart';
import 'package:sqlite3/sqlite3.dart' show sqlite3;
import 'package:uuid/uuid.dart';

part 'catalog_result.dart';
part 'recovery.dart';

typedef InitializeStore =
    Future<ConversationStore> Function(
      CommonDatabase connection,
      String id,
    );

/// Each saved ID has a separate SQLite lock outside its removable directory.
/// An exclusive transaction also excludes other connections in this process.
@dataSource
class ConversationCatalog {
  ConversationCatalog({
    required String directory,
    FileSystem fileSystem = const LocalFileSystem(),
    CommonSqlite3? sqlite,
    Uuid ids = const Uuid(),
    InitializeStore initialize = SqliteConversationStore.initialize,
  }) : _root = fileSystem.directory(directory),
       _sqlite = sqlite ?? sqlite3,
       _ids = ids,
       _initialize = initialize;

  final Directory _root;
  final CommonSqlite3 _sqlite;
  final Uuid _ids;
  final InitializeStore _initialize;

  Future<OpenConversationResult> create(
    SessionIdentity session, {
    required String primaryId,
    required String revisionId,
  }) => _open(session.id, _Create(session, primaryId, revisionId));

  Future<OpenConversationResult> open(String id) => _open(id, _Read.resume);

  Future<OpenConversationResult> _open(String id, _Opening request) async {
    if (!validSessionId(id)) {
      return const ConversationUnavailable('Invalid session ID.');
    }
    final owner = _Owner();
    try {
      final locks = _root.childDirectory('.locks');
      if (!_ensureDirectory(_root) || !_ensureDirectory(locks)) {
        return const ConversationUnavailable('Invalid storage directory.');
      }
      final key = locks.childFile('$id.lock');
      if (!_regularDatabase(key)) {
        return const ConversationUnavailable('Invalid lock file.');
      }
      final lock = owner.lock = _sqlite.open(key.path);
      try {
        lock.execute('BEGIN EXCLUSIVE');
      } on SqliteException catch (error) {
        if (error.resultCode == SqlError.SQLITE_BUSY ||
            error.resultCode == SqlError.SQLITE_LOCKED) {
          return owner.release(const ConversationBusy());
        }
        rethrow;
      }
      final directory = _root.childDirectory(id);
      final type = _type(directory);
      if (request is _Read && type == FileSystemEntityType.notFound) {
        return owner.release(const ConversationAbsent());
      }
      if (type != request.expectedDirectory) {
        return owner.release(
          const ConversationUnavailable('Session path is already in use.'),
        );
      }
      if (request is _Create) directory.createSync();
      final file = directory.childFile('session.db');
      if (!_regularDatabase(file)) {
        return owner.release(
          const ConversationUnavailable('Invalid database path.'),
        );
      }
      if (request is _Read && _type(file) == FileSystemEntityType.notFound) {
        return owner.release(const ConversationAbsent());
      }
      final db = owner.db = _sqlite.open(
        file.path,
        mode: request.mode,
      );
      if (request is _Read && !_recognized(db, id)) {
        return owner.release(
          const ConversationUnavailable('Unrecognized session format or ID.'),
        );
      }
      final store = await _initialize(db, id);
      final loaded = switch (request) {
        _Read() => await store.read(),
        _Create(:final session, :final primaryId, :final revisionId) =>
          await store.create(
            session: session,
            rootId: revisionId,
            primaryId: primaryId,
          ),
      };
      final result = request == _Read.resume && loaded is SessionRestored
          ? await _Recovery(loaded, _ids).apply(store)
          : loaded;
      return switch (result) {
        SessionRestored() => ConversationOpened._(store, result, owner),
        SessionUnreadable(:final reason) => owner.release(
          ConversationUnavailable(reason),
        ),
        SessionMissing() => owner.release(
          const ConversationUnavailable('Missing session root.'),
        ),
      };
    } on Object catch (error) {
      return owner.release(ConversationUnavailable(error.toString()));
    }
  }

  static FileSystemEntityType _type(FileSystemEntity entity) =>
      entity.fileSystem.typeSync(entity.path, followLinks: false);

  static bool _ensureDirectory(Directory directory) {
    if (_type(directory) == FileSystemEntityType.notFound) {
      directory.createSync(recursive: true);
    }
    return _type(directory) == FileSystemEntityType.directory;
  }

  static bool _regularDatabase(File file) {
    for (final suffix in ['', '-journal', '-wal', '-shm']) {
      final type = file.fileSystem.typeSync(
        '${file.path}$suffix',
        followLinks: false,
      );
      if (type != FileSystemEntityType.notFound &&
          type != FileSystemEntityType.file) {
        return false;
      }
    }
    return true;
  }

  static bool _recognized(CommonDatabase db, String id) {
    final tags = db.select('SELECT tag FROM _raindrop_migrations ORDER BY id');
    if (tags.isEmpty || tags.length > migrations.length) return false;
    for (var i = 0; i < tags.length; i++) {
      if (tags[i]['tag'] != migrations[i].tag) return false;
    }
    final identity = db.select('SELECT id FROM session');
    return identity.length == 1 && identity.single['id'] == id;
  }

  Future<ClearConversationResult> clear(String id) async {
    final result = await _open(id, _Read.inspect);
    if (result is ConversationOpenFailure) return result;
    final owner = (result as ConversationOpened)._owner;
    try {
      owner.closeDatabase();
      final directory = _root.childDirectory(id);
      if (!_removable(directory)) {
        return owner.release(
          const ConversationUnavailable('Unexpected files in session.'),
        );
      }
      directory.deleteSync(recursive: true);
      return owner.cleanupFailure() ?? const ConversationCleared();
    } on Object catch (error) {
      return owner.release(ConversationUnavailable(error.toString()));
    }
  }

  static bool _removable(Directory directory) {
    if (_type(directory) != FileSystemEntityType.directory) return false;
    for (final child in directory.listSync(followLinks: false)) {
      if (child is Directory &&
          const {'agents', 'images'}.contains(child.basename)) {
        continue;
      }
      if (child is File &&
          const {
            'session.db',
            'session.db-wal',
            'session.db-shm',
            'session.db-journal',
          }.contains(child.basename)) {
        continue;
      }
      return false;
    }
    return true;
  }

  Iterable<String> _storedIds() sync* {
    if (_type(_root) == FileSystemEntityType.notFound) return;
    if (_type(_root) != FileSystemEntityType.directory) {
      throw const FileSystemException('Invalid storage directory.');
    }
    for (final item
        in _root.listSync(followLinks: false).whereType<Directory>()) {
      if (validSessionId(item.basename) &&
          _type(item.childFile('session.db')) == FileSystemEntityType.file) {
        yield item.basename;
      }
    }
  }

  Future<ConversationListing> list() async {
    final summaries = <ConversationSummary>[];
    final issues = <String, ConversationOpenFailure>{};
    ConversationUnavailable? failure;
    try {
      for (final id in _storedIds()) {
        switch (await _open(id, _Read.inspect)) {
          case final ConversationOpenFailure problem:
            issues[id] = problem;
          case final ConversationOpened session:
            try {
              summaries.add(session.summary);
            } finally {
              if (session._owner.cleanupFailure() case final problem?) {
                issues[id] = problem;
              }
            }
        }
      }
    } on FileSystemException catch (error) {
      failure = ConversationUnavailable(error.toString());
    }
    summaries.sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
    return ConversationListing(summaries, issues, failure);
  }

  Future<ConversationClearance> clearAll({String? activeId}) async {
    final cleared = <String>{};
    final issues = <String, ConversationOpenFailure>{};
    ConversationUnavailable? failure;
    try {
      for (final id in _storedIds()) {
        final result = id == activeId
            ? const ConversationBusy()
            : await clear(id);
        switch (result) {
          case ConversationCleared():
            cleared.add(id);
          case ConversationOpenFailure():
            issues[id] = result;
        }
      }
    } on FileSystemException catch (error) {
      failure = ConversationUnavailable(error.toString());
    }
    return ConversationClearance(cleared, issues, failure);
  }
}

sealed class _Opening {
  OpenMode get mode;
  FileSystemEntityType get expectedDirectory;
}

enum _Read implements _Opening {
  inspect,
  resume;

  @override
  OpenMode get mode => OpenMode.readWrite;
  @override
  FileSystemEntityType get expectedDirectory => FileSystemEntityType.directory;
}

final class _Create implements _Opening {
  const _Create(this.session, this.primaryId, this.revisionId);

  final SessionIdentity session;
  final String primaryId;
  final String revisionId;

  @override
  OpenMode get mode => OpenMode.readWriteCreate;
  @override
  FileSystemEntityType get expectedDirectory => FileSystemEntityType.notFound;
}

final class _Owner {
  CommonDatabase? lock;
  CommonDatabase? db;

  void closeDatabase() {
    db?.close();
    db = null;
  }

  CloseConversationResult close() {
    try {
      closeDatabase();
      lock?.close();
      lock = null;
      return const ConversationClosed();
    } on Object catch (error) {
      return ConversationCloseFailed._(error.toString(), this);
    }
  }

  ConversationUnavailable? cleanupFailure() => switch (close()) {
    ConversationClosed() => null,
    final ConversationCloseFailed failure => ConversationUnavailable(
      failure.reason,
      cleanup: failure,
    ),
  };

  ConversationOpenFailure release(ConversationOpenFailure reason) =>
      cleanupFailure() ?? reason;
}
