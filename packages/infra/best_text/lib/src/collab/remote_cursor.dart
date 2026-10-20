import 'package:best_text/src/collab/anchors.dart';
import 'package:best_text/src/core/change_set.dart';
import 'package:best_text/src/core/history.dart';
import 'package:best_text/src/core/span.dart';
import 'package:best_text/src/decorations/decoration.dart';
import 'package:meta/meta.dart';
import 'package:nocterm/nocterm.dart' show VoidCallback;

/// Where another actor's cursor and selection are.
@immutable
final class RemoteCursor {
  /// [actor]'s selection, at [range].
  const RemoteCursor({required this.actor, required this.range});

  /// Whose cursor it is.
  final Actor actor;

  /// The selection, collapsed for a bare cursor.
  final AnchoredRange range;

  /// Where the cursor itself is.
  int get head => range.head.offset;

  @override
  bool operator ==(Object other) =>
      other is RemoteCursor && other.actor == actor && other.range == range;

  @override
  int get hashCode => Object.hash(actor, range);

  @override
  String toString() => 'RemoteCursor($actor, $range)';
}

/// The cursors of every actor but the local one, kept in step with the
/// text and painted as decorations.
final class RemoteCursors {
  final _cursors = <Actor, AnchoredRange>{};
  final _listeners = <VoidCallback>[];

  /// Every cursor, in the order the actors arrived.
  List<RemoteCursor> get all => [
    for (final entry in _cursors.entries)
      RemoteCursor(actor: entry.key, range: entry.value),
  ];

  /// [actor]'s selection, or null when it has none.
  AnchoredRange? of(Actor actor) => _cursors[actor];

  /// Puts [actor]'s selection at [range].
  void place(Actor actor, AnchoredRange range) {
    if (_cursors[actor] == range) return;
    _cursors[actor] = range;
    _notify();
  }

  /// Takes [actor]'s cursor away.
  void remove(Actor actor) {
    if (_cursors.remove(actor) != null) _notify();
  }

  /// Takes every cursor away.
  void clear() {
    if (_cursors.isEmpty) return;
    _cursors.clear();
    _notify();
  }

  /// Moves every cursor through [changes].
  void mapThrough(ChangeSet changes) {
    if (changes.isEmpty) return;
    _cursors.updateAll((actor, range) => range.map(changes));
    _notify();
  }

  /// The selections overlapping [span], one mark per actor.
  Iterable<Decoration> decorationsIn(Span span) sync* {
    for (final entry in _cursors.entries) {
      final range = entry.value.range;
      final selected = Span(range.start, range.end);
      if (selected.isEmpty || !selected.overlaps(span)) continue;
      yield Decoration(selected, RemoteMark(entry.key));
    }
  }

  /// Calls [listener] after every change.
  void addListener(VoidCallback listener) => _listeners.add(listener);

  /// Stops calling [listener].
  void removeListener(VoidCallback listener) => _listeners.remove(listener);

  void _notify() {
    for (final listener in List.of(_listeners)) {
      listener();
    }
  }
}
