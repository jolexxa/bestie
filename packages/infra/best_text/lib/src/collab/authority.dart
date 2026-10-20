import 'package:best_text/src/collab/anchors.dart';
import 'package:best_text/src/collab/remote_cursor.dart';
import 'package:best_text/src/core/change_set.dart';
import 'package:best_text/src/core/history.dart';
import 'package:best_text/src/view/editor_controller.dart';
import 'package:meta/meta.dart';

/// Changes by [actor] written against the text as it was at [baseVersion].
@immutable
final class Update {
  /// [changes] by [actor] against version [baseVersion].
  const Update({
    required this.changes,
    required this.actor,
    required this.baseVersion,
  });

  /// What to replace, in offsets of the base version.
  final List<Change> changes;

  /// Who made the update.
  final Actor actor;

  /// The version the offsets refer to.
  final int baseVersion;
}

/// What became of an update.
@immutable
sealed class ReceiveResult {
  const ReceiveResult();

  /// The text's version after the update was handled.
  int get version;
}

/// The update landed and the text is now at [version].
final class UpdateApplied extends ReceiveResult {
  /// Landed; the text is at [version].
  const UpdateApplied(this.version);

  @override
  final int version;

  @override
  bool operator ==(Object other) =>
      other is UpdateApplied && other.version == version;

  @override
  int get hashCode => version.hashCode;

  @override
  String toString() => 'UpdateApplied($version)';
}

/// The update was refused for [reason]; the text is still at [version], so
/// the author should read it again.
final class EditRejected extends ReceiveResult {
  /// Refused for [reason] at [version].
  const EditRejected(this.reason, this.version);

  /// Why it was refused.
  final RejectReason reason;

  @override
  final int version;

  @override
  bool operator ==(Object other) =>
      other is EditRejected &&
      other.reason == reason &&
      other.version == version;

  @override
  int get hashCode => Object.hash(reason, version);

  @override
  String toString() => 'EditRejected(${reason.name}, $version)';
}

/// Why an update was refused.
enum RejectReason {
  /// The base version is newer than the text.
  unknownVersion,

  /// The base version is too old to rebase from, or the text was reloaded.
  forgottenVersion,

  /// A change named offsets outside the base version's text.
  outOfRange,

  /// Text the update replaces was edited after it was read.
  targetChanged,
}

/// The one place every actor's changes are ordered.
///
/// The controller holds the text and counts versions; the authority
/// rebases an update written against an older version through everything
/// since, applies it, and keeps the remote cursors following the text.
final class Authority {
  /// An authority over the controller's text.
  Authority(this._controller) : _seenVersion = _controller.version {
    _controller.addListener(_followChanges);
  }

  final EditorController _controller;
  int _seenVersion;

  /// Every remote actor's cursor.
  final RemoteCursors cursors = RemoteCursors();

  /// The text as it is now.
  String get text => _controller.text;

  /// The version of [text].
  int get version => _controller.version;

  /// Applies [update], rebased through every change since its base
  /// version, and moves its actor's cursor to the end of what it wrote.
  ReceiveResult receive(Update update) {
    if (update.baseVersion > version) {
      return EditRejected(RejectReason.unknownVersion, version);
    }
    final since = _controller.changesSince(update.baseVersion);
    if (since == null) {
      return EditRejected(RejectReason.forgottenVersion, version);
    }
    for (final change in update.changes) {
      if (change.from < 0 ||
          change.from > change.to ||
          change.to > since.length) {
        return EditRejected(RejectReason.outOfRange, version);
      }
      if (_edited(since, change.from, change.to)) {
        return EditRejected(RejectReason.targetChanged, version);
      }
    }
    final rebased = ChangeSet.of(update.changes, since.length).map(since);
    if (rebased.isEmpty) {
      cursors.place(update.actor, AnchoredRange.cursor(text.length));
      return UpdateApplied(version);
    }
    _controller.apply(rebased, actor: update.actor, kind: EditKind.other);
    cursors.place(update.actor, AnchoredRange.cursor(_endOfLast(rebased)));
    return UpdateApplied(version);
  }

  /// Stops following the controller.
  void dispose() => _controller.removeListener(_followChanges);

  void _followChanges() {
    final changes = _controller.changesSince(_seenVersion);
    _seenVersion = _controller.version;
    if (changes == null) {
      cursors.clear();
    } else {
      cursors.mapThrough(changes);
    }
  }

  /// Whether [changes] replaced any of the text strictly inside
  /// `[from, to)`; an edit at either edge leaves the target as it was.
  static bool _edited(ChangeSet changes, int from, int to) {
    var edited = false;
    changes.iterChanges((fromA, toA, fromB, toB, inserted) {
      if (fromA < to && toA > from) edited = true;
    });
    return edited;
  }

  /// Where the last replacement in [changes] ends in the new text.
  static int _endOfLast(ChangeSet changes) {
    var end = 0;
    changes.iterChanges((fromA, toA, fromB, toB, inserted) => end = toB);
    return end;
  }
}
