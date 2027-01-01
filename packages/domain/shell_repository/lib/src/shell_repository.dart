import 'dart:async';

import 'package:agentic_terminal/agentic_terminal.dart';
import 'package:intentions/intentions.dart';
import 'package:shell_history_store/shell_history_store.dart';
import 'package:shell_repository/src/session/recorded_shell.dart';
import 'package:shell_repository/src/session/replay_result.dart';
import 'package:shell_repository/src/session/shell_history_page.dart';
import 'package:shell_repository/src/session/shell_history_reader.dart';
import 'package:shell_repository/src/session/shell_session.dart';
import 'package:shell_repository/src/session/shell_session_history.dart';
import 'package:shell_repository/src/session/shell_session_request.dart';
import 'package:shell_repository/src/session/shell_session_summary.dart';
import 'package:shell_repository/src/session/shell_tracked_session.dart';
import 'package:shell_repository/src/session/single_use_shell_end.dart';
import 'package:terminal_screen/terminal_screen.dart';

/// Domain-layer repository that owns the lifecycle of [ShellSession]s and
/// publishes the roster as it changes.
@repository
class ShellRepository {
  /// Spawns every session through [host] and keeps what each records in
  /// [history].
  ShellRepository({
    required TerminalHost host,
    required ShellHistoryStore history,
  }) : _host = host,
       _store = history;

  final TerminalHost _host;
  final ShellHistoryStore _store;
  final Map<ShellSessionId, ShellTrackedSession> _sessions = {};
  final Map<ShellSessionId, ShellSessionHistory> _histories = {};
  final Map<ShellSessionId, Completer<SingleUseShellEnd>> _endings = {};
  final _closing = <ShellSessionId, Future<ShellHistoryPage>>{};
  final _summariesController =
      StreamController<List<ShellSessionSummary>>.broadcast();

  int _counter = 0;
  bool _disposed = false;

  // ── Access ────────────────────────────────────────────

  /// Emits the roster each time it changes — a session opens, closes, or
  /// moves through its lifecycle.
  Stream<List<ShellSessionSummary>> get sessionsStream =>
      _summariesController.stream;

  /// Current roster snapshot.
  List<ShellSessionSummary> get sessions => List.unmodifiable([
    for (final tracked in _sessions.values) tracked.summary,
  ]);

  /// The session registered under [id], or null once it has been closed.
  ShellSession? sessionFor(ShellSessionId id) => _sessions[id]?.session;

  /// Single-use shells running right now, which is as many as are recording.
  int get runningSingleUseShells => _sessions.values
      .where((tracked) => tracked.session is SingleUseShell)
      .length;

  // ── History ──────────────────────────────────────────

  /// The characters of the history at [path] from [at], as many as
  /// [length] holds.
  Future<ShellHistoryPage> readHistory(
    String path, {
    required int length,
    int at = 0,
    int? readableBytes,
  }) => _reading(
    path,
    readableBytes,
    (reader) => reader.window(at: at, length: length),
  );

  /// How many bytes the record at [path] takes on disk, or null when nothing
  /// was recorded there.
  Future<int?> historyExtent(String path) => _store.sizeOf(path);

  /// The recorded history at [path] put back on a terminal of its own.
  Future<ReplayResult> recordedShellFor(
    String path, {
    required int scrollbackBytes,
    int rows = 24,
    int cols = 80,
    int? readableBytes,
  }) async {
    if (readableBytes == null && _liveHistoryAt(path) != null) {
      return const NoReplay();
    }
    return switch (await _store.tail(
      path,
      readableBytes: readableBytes,
      rows: rows,
      cols: cols,
      scrollbackBytes: scrollbackBytes,
    )) {
      null => const NoReplay(),
      final tail => ReplayReady(
        RecordedShell(
          screen: tail.screen,
          totalLines: tail.totalLines,
          totalChars: tail.totalChars,
          clippedAtStart: tail.clippedAtStart,
        ),
      ),
    };
  }

  /// Runs [read] against whichever reader serves [path] — a live history if
  /// one records it, else a stored one opened and closed for the read.
  Future<T> _reading<T>(
    String path,
    int? readableBytes,
    Future<T> Function(ShellHistoryReader reader) read,
  ) async {
    final live = readableBytes == null ? _liveHistoryAt(path) : null;
    if (live != null) return read(live);
    final record = await _store.open(path, readableBytes: readableBytes);
    final reader = record == null
        ? ShellEmptyHistory(_store.pathOf(path))
        : ShellStoredHistory(record);
    try {
      return await read(reader);
    } finally {
      await reader.dispose();
    }
  }

  /// The history a session is still writing at [path], if any is.
  ShellSessionHistory? _liveHistoryAt(String path) {
    final resolved = _store.pathOf(path);
    for (final history in _histories.values) {
      if (history.path == resolved) return history;
    }
    return null;
  }

  /// What a session nobody asked to record has to show for itself.
  static final ShellHistoryPage _nothingCaptured = ShellHistoryPage.empty(
    at: 0,
    totalChars: 0,
    totalLines: 0,
  );

  // ── Lifecycle ─────────────────────────────────────────

  /// Brings up an interactive shell described by [request] and tracks it.
  InteractiveShell open(ShellSessionRequest request) {
    final id = 'shell:${_counter++}';
    final session = InteractiveShell(id: id, host: _host, request: request);
    _sessions[id] = ShellTrackedSession(
      session: session,
      stateSub: session.stream.listen((_) => _emit()),
      titleSub: session.titleChanges.listen((_) => _emit()),
    );
    _emit();
    return session;
  }

  Future<ShellRecording> prepareRecording(String path) async =>
      ShellRecording._(await _store.create(path));

  /// Takes ownership of the prepared recording at launch.
  Future<SingleUseShell> openSingleUse(
    ShellSessionRequest request, {
    required ShellRecording recording,
    required int endingChars,
  }) async {
    final record = recording._record;
    final id = 'shell:${_counter++}';
    final ending = Completer<SingleUseShellEnd>();
    final session = SingleUseShell(
      id: id,
      host: _host,
      request: request,
      end: ending.future,
    );
    _endings[id] = ending;
    _histories[id] = ShellSessionHistory(
      session: session,
      record: record,
      endingChars: endingChars,
    );
    _sessions[id] = ShellTrackedSession(
      session: session,
      stateSub: session.stream.listen((_) {
        _emit();
        if (session.atRest) unawaited(close(id));
      }),
      titleSub: session.titleChanges.listen((_) => _emit()),
    );
    _emit();
    return session;
  }

  /// Closes the session under [id], keeping whatever it recorded and answering
  /// with the end of that record.
  Future<ShellHistoryPage> close(ShellSessionId id) => _closing.putIfAbsent(
    id,
    () => _close(id).whenComplete(() {
      unawaited(_closing.remove(id));
    }),
  );

  Future<ShellHistoryPage> _close(ShellSessionId id) async {
    final tracked = _sessions.remove(id);
    if (tracked == null) return _nothingCaptured;
    final ending = _endings.remove(id);
    final history = _histories.remove(id);
    var page = _nothingCaptured;
    RecordedShell? replay;
    var released = false;
    try {
      if (history != null) {
        if (_disposed) {
          await history.abandon();
        } else {
          page = await history.finish();
          replay = _handover(tracked.session, page);
        }
      }
    } finally {
      try {
        await tracked.release();
        released = true;
      } on Object {
        if (ending == null) rethrow;
      } finally {
        ending?.complete(
          SingleUseShellEnd(page: page, replay: replay, released: released),
        );
      }
    }
    _emit();
    return page;
  }

  /// The screen [session] drew [page]'s record on, or null when what is on it
  /// is not the record.
  static RecordedShell? _handover(ShellSession session, ShellHistoryPage page) {
    final screen = session.screen;
    if (screen == null ||
        screen.onAltScreen ||
        screen.resizeBehavior is RepaintingResize) {
      return null;
    }
    return RecordedShell(
      screen: screen,
      totalLines: page.totalLines,
      totalChars: page.body.extent.offset,
      clippedAtStart: screen.evictedSelectionChars > 0,
    );
  }

  /// Closes every session and stops publishing. Idempotent.
  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    await Future.wait([
      ..._closing.values,
      ..._sessions.keys.toList().map(close),
    ]);
    await _summariesController.close();
  }

  void _emit() {
    if (_disposed || _summariesController.isClosed) return;
    _summariesController.add(sessions);
  }
}

@model
class ShellRecording {
  ShellRecording._(this._record);
  final RecordFile _record;
  String get path => _record.path;
  Future<void> close() => _record.close();
}
