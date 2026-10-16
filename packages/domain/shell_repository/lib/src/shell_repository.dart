import 'dart:async';
import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:agentic_terminal/agentic_terminal.dart';
import 'package:files_data_source/files_data_source.dart';
import 'package:intentions/intentions.dart';
import 'package:shell_repository/src/session/recorded_shell.dart';
import 'package:shell_repository/src/session/replay_result.dart';
import 'package:shell_repository/src/session/session_transcript.dart';
import 'package:shell_repository/src/session/shell_session.dart';
import 'package:shell_repository/src/session/shell_session_request.dart';
import 'package:shell_repository/src/session/shell_session_summary.dart';
import 'package:shell_repository/src/session/single_use_shell_end.dart';
import 'package:shell_repository/src/session/tracked_session.dart';
import 'package:shell_repository/src/session/transcript_page.dart';
import 'package:shell_repository/src/session/transcript_reader.dart';
import 'package:terminal_screen/terminal_screen.dart';

/// Domain-layer repository that owns the lifecycle of [ShellSession]s and
/// publishes the roster as it changes.
@repository
class ShellRepository {
  /// Spawns every session through [host] and persists transcripts with
  /// [files].
  ShellRepository({required TerminalHost host, required FilesDataSource files})
    : _host = host,
      _files = files;

  final TerminalHost _host;
  final FilesDataSource _files;
  final Map<ShellSessionId, TrackedSession> _sessions = {};
  final Map<ShellSessionId, SessionTranscript> _transcripts = {};
  final Map<ShellSessionId, Completer<SingleUseShellEnd>> _endings = {};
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

  // ── Transcripts ───────────────────────────────────────

  /// The characters of the transcript at [path] from [at], as many as
  /// [length] holds.
  Future<TranscriptPage> readTranscript(
    String path, {
    required int length,
    int at = 0,
  }) => _reading(path, (reader) => reader.window(at: at, length: length));

  /// The bytes that draw [limit] lines of the transcript at [path] from
  /// [offset] back onto a terminal.
  Future<Uint8List> replayTranscript(
    String path, {
    int offset = 0,
    int? limit,
  }) => _reading(path, (reader) => reader.ansi(offset: offset, limit: limit));

  /// How many bytes the record at [path] takes on disk, or null when nothing
  /// was recorded there.
  Future<int?> transcriptExtent(String path) async =>
      (await _files.factsOf(_files.pathOf(path)))?.size;

  /// The recorded transcript at [path] put back on a terminal of its own,
  /// parsed off the main isolate.
  Future<ReplayResult> recordedShellFor(
    String path, {
    required int scrollbackBytes,
    int rows = 24,
    int cols = 80,
  }) async {
    final resolved = _files.pathOf(path);
    for (final transcript in _transcripts.values) {
      if (transcript.path != resolved) continue;
      final tail = await _tailOf(transcript, scrollbackBytes);
      return ReplayReady(
        _replayOf(await Isolate.run(() => tail.parse(rows, cols)), tail),
      );
    }
    if (await _files.factsOf(resolved) == null) return const NoReplay();
    final files = _files;
    final parsed = await Isolate.run(() async {
      final record = await files.openRecords(resolved);
      if (record == null) return null;
      final reader = StoredTranscript(record);
      try {
        final tail = await _tailOf(reader, scrollbackBytes);
        return _ParsedTail(tail.parse(rows, cols), tail);
      } finally {
        await reader.dispose();
      }
    });
    if (parsed == null) return const NoReplay();
    return ReplayReady(_replayOf(parsed.screen, parsed.tail));
  }

  /// The end of [reader] that [scrollbackBytes] can hold once parsed, with the
  /// facts about the whole it was cut from.
  static Future<_TranscriptTail> _tailOf(
    TranscriptReader reader,
    int scrollbackBytes,
  ) async {
    final limit = math.max(1, scrollbackBytes ~/ lineOverheadBytes);
    final offset = math.max(0, reader.lines - limit);
    return _TranscriptTail(
      ansi: await reader.ansi(offset: offset, limit: limit),
      scrollbackBytes: scrollbackBytes,
      totalLines: reader.lines,
      totalChars: reader.chars,
      clippedAtStart: offset > 0,
    );
  }

  static RecordedShell _replayOf(Screen screen, _TranscriptTail tail) =>
      RecordedShell(
        screen: screen,
        totalLines: tail.totalLines,
        totalChars: tail.totalChars,
        clippedAtStart: tail.clippedAtStart,
      );

  /// Runs [read] against whichever reader serves [path] — a live transcript if
  /// one records it, else a stored one opened and closed for the read.
  Future<T> _reading<T>(
    String path,
    Future<T> Function(TranscriptReader reader) read,
  ) async {
    final resolved = _files.pathOf(path);
    for (final transcript in _transcripts.values) {
      if (transcript.path == resolved) return read(transcript);
    }
    final record = await _files.openRecords(resolved);
    final reader = record == null
        ? EmptyTranscript(resolved)
        : StoredTranscript(record);
    try {
      return await read(reader);
    } finally {
      await reader.dispose();
    }
  }

  /// What a session nobody asked to record has to show for itself.
  static final TranscriptPage _nothingCaptured = TranscriptPage.empty(
    at: 0,
    totalChars: 0,
    totalLines: 0,
  );

  // ── Lifecycle ─────────────────────────────────────────

  /// Brings up an interactive shell described by [request] and tracks it.
  InteractiveShell open(ShellSessionRequest request) {
    final id = 'shell:${_counter++}';
    final session = InteractiveShell(id: id, host: _host, request: request);
    _sessions[id] = TrackedSession(
      session: session,
      stateSub: session.stream.listen((_) => _emit()),
      titleSub: session.titleChanges.listen((_) => _emit()),
    );
    _emit();
    return session;
  }

  /// Brings up a single-use shell recording to [path], and reaps it once it
  /// settles.
  Future<SingleUseShell> openSingleUse(
    ShellSessionRequest request, {
    required String path,
    required int endingChars,
  }) async {
    final record = await _files.openRecordFile(path);
    final id = 'shell:${_counter++}';
    final ending = Completer<SingleUseShellEnd>();
    final session = SingleUseShell(
      id: id,
      host: _host,
      request: request,
      end: ending.future,
    );
    _endings[id] = ending;
    _transcripts[id] = SessionTranscript(
      session: session,
      record: record,
      endingChars: endingChars,
    );
    _sessions[id] = TrackedSession(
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
  Future<TranscriptPage> close(ShellSessionId id) async {
    final tracked = _sessions.remove(id);
    if (tracked == null) return _nothingCaptured;
    final page =
        await (_transcripts.remove(id)?.finish() ??
            Future.value(_nothingCaptured));
    _endings
        .remove(id)
        ?.complete(
          SingleUseShellEnd(
            page: page,
            replay: _handover(tracked.session, page),
          ),
        );
    await tracked.release();
    _emit();
    return page;
  }

  /// The screen [session] drew [page]'s record on, or null when what is on it
  /// is not the record.
  static RecordedShell? _handover(ShellSession session, TranscriptPage page) {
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
    for (final transcript in _transcripts.values) {
      await transcript.abandon();
    }
    _transcripts.clear();
    for (final ending in _endings.values) {
      if (ending.isCompleted) continue;
      ending.complete(SingleUseShellEnd(page: _nothingCaptured));
    }
    _endings.clear();
    for (final tracked in _sessions.values) {
      await tracked.release();
    }
    _sessions.clear();
    await _summariesController.close();
  }

  void _emit() {
    if (_disposed || _summariesController.isClosed) return;
    _summariesController.add(sessions);
  }
}

/// The end of a transcript, read but not yet drawn, and what it was cut from.
final class _TranscriptTail {
  const _TranscriptTail({
    required this.ansi,
    required this.scrollbackBytes,
    required this.totalLines,
    required this.totalChars,
    required this.clippedAtStart,
  });

  final Uint8List ansi;
  final int scrollbackBytes;
  final int totalLines;
  final int totalChars;
  final bool clippedAtStart;

  Screen parse(int rows, int cols) => Screen.fromAnsi(
    ansi,
    rows: rows,
    cols: cols,
    scrollbackBytes: scrollbackBytes,
  );
}

/// A tail drawn onto its screen, as one isolate hands it to another.
final class _ParsedTail {
  const _ParsedTail(this.screen, this.tail);

  final Screen screen;
  final _TranscriptTail tail;
}
