import 'package:best_text/src/core/change_set.dart';
import 'package:best_text/src/core/editing_ops.dart';
import 'package:best_text/src/core/editor_document.dart';
import 'package:best_text/src/core/history.dart';
import 'package:best_text/src/core/selection.dart';
import 'package:clock/clock.dart';
import 'package:nocterm/nocterm.dart' show Listenable, VoidCallback;

/// The one mutable thing: the document and its history.
///
/// Every change goes through [apply], which records it, advances the
/// version, and tells listeners. Hosts read [text] and [selection] and may
/// set them; setting [text] loads a new document and forgets the history.
final class EditorController implements Listenable {
  /// A controller over [text], grouping undo with [clock].
  EditorController({String? text, Clock? clock})
    : _document = EditorDocument(text: text ?? ''),
      _history = History(clock: clock);

  static const _rememberedChanges = 8;

  EditorDocument _document;
  History _history;
  final _listeners = <VoidCallback>[];
  final _recent = <_VersionedChange>[];
  var _version = 0;

  /// The text and selection.
  EditorDocument get document => _document;

  /// The undo and redo stacks.
  History get history => _history;

  /// Counts every text change, so a view can ask what changed since it
  /// last looked.
  int get version => _version;

  /// The text, with `\n` line endings.
  String get text => _document.text;

  /// Loads [value] as a new document with the cursor at its end, forgetting
  /// the history.
  set text(String value) {
    if (value == _document.text) return;
    _document = EditorDocument(text: value);
    _history = History(clock: _history.clock);
    _recent.clear();
    _version++;
    _notify();
  }

  /// The cursor and any selected spans.
  Selection get selection => _document.selection;

  /// Moves the selection without editing, closing the open undo group.
  set selection(Selection value) {
    final snapped = _document.withSelection(value).selection;
    if (snapped == _document.selection) return;
    _document = _document.withSelection(snapped);
    _history.cursorMoved();
    _notify();
  }

  /// The changes since [version], composed into one set, or null when they
  /// are no longer remembered or the text was reloaded.
  ChangeSet? changesSince(int version) {
    if (version == _version) return ChangeSet.empty(_document.length);
    ChangeSet? composed;
    for (final entry in _recent) {
      if (entry.version <= version) continue;
      if (composed == null && entry.version != version + 1) return null;
      composed = composed == null
          ? entry.changes
          : composed.compose(entry.changes);
    }
    return composed;
  }

  /// Applies [changes] by [actor] as an edit of [kind], then selects
  /// [selection] or lets the selection follow the text.
  ApplyResult apply(
    ChangeSet changes, {
    required Actor actor,
    required EditKind kind,
    Selection? selection,
  }) {
    final result = _document.apply(changes, selection: selection);
    if (result is Applied) {
      _history.record(
        changes: changes,
        before: _document,
        actor: actor,
        kind: kind,
      );
      _commit(result.document, changes);
    }
    return result;
  }

  /// Carries out [result] from an editing operation for [actor] as [kind].
  void perform(
    OpResult result, {
    required Actor actor,
    required EditKind kind,
  }) {
    switch (result) {
      case Edited(:final changes, :final selection):
        apply(changes, actor: actor, kind: kind, selection: selection);
      case Moved(:final selection):
        this.selection = selection;
      case Unchanged():
        break;
    }
  }

  /// Undoes [actor]'s latest group.
  UndoResult undo(Actor actor) => _restore(_history.undo(actor, _document));

  /// Redoes [actor]'s latest undone group.
  UndoResult redo(Actor actor) => _restore(_history.redo(actor, _document));

  /// Empties the text.
  void clear() => text = '';

  @override
  void addListener(VoidCallback listener) => _listeners.add(listener);

  @override
  void removeListener(VoidCallback listener) => _listeners.remove(listener);

  /// Drops every listener.
  void dispose() => _listeners.clear();

  UndoResult _restore(UndoResult result) {
    if (result case Undone(:final changes, :final selection)) {
      final applied = _document.apply(changes, selection: selection) as Applied;
      _commit(applied.document, changes);
    }
    return result;
  }

  void _commit(EditorDocument document, ChangeSet changes) {
    _document = document;
    _version++;
    _recent.add(_VersionedChange(_version, changes));
    if (_recent.length > _rememberedChanges) _recent.removeAt(0);
    _notify();
  }

  void _notify() {
    for (final listener in List.of(_listeners)) {
      listener();
    }
  }
}

final class _VersionedChange {
  const _VersionedChange(this.version, this.changes);

  final int version;
  final ChangeSet changes;
}
