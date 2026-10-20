import 'package:best_text/src/core/change_set.dart';
import 'package:best_text/src/core/editor_document.dart';
import 'package:best_text/src/core/selection.dart';
import 'package:clock/clock.dart';
import 'package:meta/meta.dart';

/// Someone who edits: the user, or a model writing through tool calls.
/// Each actor undoes only its own changes.
@immutable
final class Actor {
  /// An actor known as [id].
  const Actor(this.id);

  /// The person at the keyboard.
  static const user = Actor('user');

  /// What tells actors apart.
  final String id;

  @override
  bool operator ==(Object other) => other is Actor && other.id == id;

  @override
  int get hashCode => id.hashCode;

  @override
  String toString() => 'Actor($id)';
}

/// What a change was, for deciding whether it joins the open undo group.
enum EditKind {
  /// Typed text; consecutive insertions at the cursor join.
  typing,

  /// A backspace or delete; consecutive deletions at the cursor join.
  deleting,

  /// Anything else: a paste, a newline, an indent, a chip. Never joins.
  other,
}

/// What undoing or redoing asks the editor to do.
sealed class UndoResult {
  const UndoResult();
}

/// Apply [changes] and then select [selection].
final class Undone extends UndoResult {
  /// The changes that restore the earlier text and where the cursor was.
  const Undone({required this.changes, required this.selection});

  /// The changes against the current document.
  final ChangeSet changes;

  /// The selection from before the undone group.
  final Selection selection;
}

/// The actor has no group to undo or redo.
final class NothingToUndo extends UndoResult {
  /// Nothing to apply.
  const NothingToUndo();
}

/// One undoable step: how to undo it from the current document, and the
/// selection to restore.
final class UndoGroup {
  UndoGroup._({required this.inverted, required this.selectionBefore});

  /// The changes that undo the group, kept valid against the current
  /// document by mapping through every later change.
  ChangeSet inverted;

  /// Where the cursor was before the group, mapped the same way.
  Selection selectionBefore;

  /// Rebases over [changes], made against the current document. The
  /// selection lives in the document before the group, so it maps through
  /// [changes] rebased to that document.
  void _mapThrough(ChangeSet changes) {
    final beforeGroup = changes.map(inverted, before: true);
    inverted = inverted.map(changes);
    selectionBefore = selectionBefore.map(beforeGroup);
  }
}

/// Whether the next change joins the group being typed into.
sealed class UndoGrouping {
  const UndoGrouping();

  /// The grouping after a change by [actor] of [kind] ending at [edge],
  /// recorded at [now].
  UndoGrouping onEdit(Actor actor, EditKind kind, int edge, DateTime now) =>
      kind == EditKind.other
      ? const Closed()
      : Open(actor: actor, kind: kind, edge: edge, lastEditAt: now);

  /// The grouping after the cursor moves on its own.
  UndoGrouping onCursorMove() => const Closed();
}

/// No group is open; the next change starts one.
final class Closed extends UndoGrouping {
  /// Nothing open.
  const Closed();
}

/// A group of [kind] by [actor] is open, its last change ending at [edge].
final class Open extends UndoGrouping {
  /// A group that the next matching change joins.
  const Open({
    required this.actor,
    required this.kind,
    required this.edge,
    required this.lastEditAt,
  });

  /// Who is typing.
  final Actor actor;

  /// Whether the group inserts or deletes.
  final EditKind kind;

  /// Where the cursor sits after the group's last change.
  final int edge;

  /// When the last change joined.
  final DateTime lastEditAt;

  /// True when [change] by [actor] of [kind] at [now] continues this group:
  /// same actor and kind, within [interval], and touching [edge].
  bool accepts(
    Actor actor,
    EditKind kind,
    Change change,
    DateTime now,
    Duration interval,
  ) {
    if (actor != this.actor || kind != this.kind) return false;
    if (now.difference(lastEditAt) > interval) return false;
    return switch (kind) {
      EditKind.typing => change.from == edge && change.to == edge,
      EditKind.deleting => change.from == edge || change.to == edge,
      EditKind.other => false,
    };
  }
}

final class _ActorStacks {
  final undo = <UndoGroup>[];
  final redo = <UndoGroup>[];
}

/// Undo and redo stacks per actor over change sets.
///
/// Every recorded change maps every other group through itself, so a
/// group stays undoable after other actors have edited around it.
final class History {
  /// A history that joins consecutive typing within [groupingInterval],
  /// reading the time from [clock].
  History({
    this.groupingInterval = const Duration(milliseconds: 500),
    Clock? clock,
  }) : _clock = clock ?? const Clock();

  /// How long a pause closes the open typing group.
  final Duration groupingInterval;

  final Clock _clock;

  /// The clock undo grouping reads the time from.
  Clock get clock => _clock;
  final _stacks = <Actor, _ActorStacks>{};
  UndoGrouping _grouping = const Closed();

  /// How the next change will be grouped.
  UndoGrouping get grouping => _grouping;

  /// True when [actor] has a group to undo.
  bool canUndo(Actor actor) => _stacksFor(actor).undo.isNotEmpty;

  /// True when [actor] has a group to redo.
  bool canRedo(Actor actor) => _stacksFor(actor).redo.isNotEmpty;

  /// Records [changes] by [actor] against [before], joining the open group
  /// when [kind] and position allow, else opening a new one. Clears the
  /// actor's redo stack and maps every other group through the change.
  void record({
    required ChangeSet changes,
    required EditorDocument before,
    required Actor actor,
    required EditKind kind,
  }) {
    if (changes.isEmpty) return;
    final now = _clock.now();
    final stacks = _stacksFor(actor);
    final inverted = changes.invert(before.text);
    final single = changes.changes.length == 1 ? changes.changes.single : null;
    final grouping = _grouping;
    final joins =
        grouping is Open &&
        single != null &&
        stacks.undo.isNotEmpty &&
        grouping.accepts(actor, kind, single, now, groupingInterval);
    if (joins) {
      final top = stacks.undo.last;
      top.inverted = inverted.compose(top.inverted);
    } else {
      stacks.undo.add(
        UndoGroup._(inverted: inverted, selectionBefore: before.selection),
      );
    }
    stacks.redo.clear();
    _mapOthersThrough(changes, except: stacks.undo.last);
    final edge = single == null
        ? 0
        : (kind == EditKind.deleting
              ? single.from
              : single.from + single.insert.length);
    _grouping = _grouping.onEdit(actor, kind, edge, now);
  }

  /// Closes the open group because the cursor moved without editing.
  void cursorMoved() {
    _grouping = _grouping.onCursorMove();
  }

  /// Undoes [actor]'s latest group against [current], leaving a redo group.
  UndoResult undo(Actor actor, EditorDocument current) {
    final stacks = _stacksFor(actor);
    return _pop(from: stacks.undo, to: stacks.redo, current: current);
  }

  /// Redoes [actor]'s latest undone group against [current].
  UndoResult redo(Actor actor, EditorDocument current) {
    final stacks = _stacksFor(actor);
    return _pop(from: stacks.redo, to: stacks.undo, current: current);
  }

  UndoResult _pop({
    required List<UndoGroup> from,
    required List<UndoGroup> to,
    required EditorDocument current,
  }) {
    if (from.isEmpty) return const NothingToUndo();
    final group = from.removeLast();
    final opposite = UndoGroup._(
      inverted: group.inverted.invert(current.text),
      selectionBefore: current.selection,
    );
    to.add(opposite);
    _mapOthersThrough(group.inverted, except: opposite);
    _grouping = const Closed();
    return Undone(changes: group.inverted, selection: group.selectionBefore);
  }

  void _mapOthersThrough(ChangeSet changes, {required UndoGroup except}) {
    for (final stacks in _stacks.values) {
      for (final group in stacks.undo.followedBy(stacks.redo)) {
        if (!identical(group, except)) group._mapThrough(changes);
      }
    }
  }

  _ActorStacks _stacksFor(Actor actor) =>
      _stacks.putIfAbsent(actor, _ActorStacks.new);
}
